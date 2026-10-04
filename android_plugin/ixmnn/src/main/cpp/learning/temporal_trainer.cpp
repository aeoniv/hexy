#include "temporal_trainer.hpp"

#include <MNN/expr/ExprCreator.hpp>
#include <MNN/expr/ExecutorScope.hpp>
#include <MNN/expr/Module.hpp>

#include "ParameterOptimizer.hpp"
#include "Transformer.hpp"

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <limits>
#include <numeric>
#include <utility>

namespace ix64::learning {
namespace {

using MNN::Express::Module;
using MNN::Express::NCHW;
using MNN::Express::NC4HW4;
using MNN::Express::VARP;
using namespace MNN::Express;

constexpr std::uint32_t kMinClasses = 2;
constexpr std::uint32_t kMaxClasses = 32;
constexpr std::size_t kMaxExamplesPerSplit = 4096;
constexpr float kMaxAbsInput = 1.0e6f;
constexpr float kNormalizerFloor = 1.0e-6f;
constexpr float kProbabilityFloor = 1.0e-7f;
constexpr float kExportTolerance = 2.0e-4f;
// Train-split parity is checked in full only up to this size; above it, the
// (always-checked-in-full) validation split alone still guards export
// correctness, so we avoid an unbounded extra cost on large train sets.
constexpr std::size_t kExportParityMaxTrainSamples = 512;

struct Normalizer {
    std::array<float, kTemporalChannels> mean{};
    std::array<float, kTemporalChannels> inv_std{};
};

bool finite(float value) {
    return std::isfinite(static_cast<double>(value));
}

bool file_exists(const std::string& path) {
    std::ifstream file(path, std::ios::binary);
    return file.good();
}

bool valid_path(const std::string& path) {
    return !path.empty() && path.size() <= 1024 &&
           path.find('\0') == std::string::npos;
}

bool cancelled(const TemporalTrainConfig& config) {
    if (!config.is_cancelled) {
        return false;
    }
    try {
        return config.is_cancelled();
    } catch (...) {
        return true;
    }
}

class DeterministicRandom {
public:
    explicit DeterministicRandom(std::uint32_t seed)
        : state_(static_cast<std::uint64_t>(seed) + 0x9e3779b97f4a7c15ULL) {}

    std::uint32_t next_u32() {
        state_ += 0x9e3779b97f4a7c15ULL;
        std::uint64_t value = state_;
        value = (value ^ (value >> 30U)) * 0xbf58476d1ce4e5b9ULL;
        value = (value ^ (value >> 27U)) * 0x94d049bb133111ebULL;
        value ^= value >> 31U;
        return static_cast<std::uint32_t>(value >> 32U);
    }

    float symmetric(float limit) {
        return (2.0f * unit() - 1.0f) * limit;
    }

    // Uniform float in [0, 1).
    float unit() {
        return static_cast<float>(next_u32() >> 8U) / static_cast<float>(1U << 24U);
    }

    // Uniform float in [minimum, maximum].
    float uniform(float minimum, float maximum) {
        return minimum + unit() * (maximum - minimum);
    }

    // Standard normal deviate via Box-Muller, using two independent uniforms
    // clamped away from 0 so the log() argument never underflows to -inf.
    float gaussian() {
        const float u1 = std::max(1.0e-7f, unit());
        const float u2 = unit();
        constexpr float kTwoPi = 6.283185307179586f;
        const float radius = std::sqrt(-2.0f * std::log(u1));
        return radius * std::cos(kTwoPi * u2);
    }

private:
    std::uint64_t state_;
};

std::vector<float> xavier(DeterministicRandom* random, std::size_t count,
                          std::uint32_t fan_in, std::uint32_t fan_out) {
    const float limit = std::sqrt(6.0f / static_cast<float>(fan_in + fan_out));
    std::vector<float> values(count);
    for (float& value : values) {
        value = random->symmetric(limit);
    }
    return values;
}

VARP dense(VARP input, VARP weight, VARP bias) {
    return _MatMul(input, weight, false, true) + bias;
}

// Number of equal-width temporal pooling bins the trunk features are split
// into before the dense head. kTemporalSamples must divide evenly by this.
constexpr std::uint32_t kTemporalPoolBins = 4;
static_assert(kTemporalSamples % kTemporalPoolBins == 0,
             "kTemporalSamples must be evenly divisible by kTemporalPoolBins "
             "so the trunk's temporal split has no remainder bin");
constexpr std::uint32_t kTemporalPoolBinWidth = kTemporalSamples / kTemporalPoolBins;

// Numerically stable log-softmax: logits - logsumexp(logits), reducing over
// the class axis (axis 1 of a [batch, class_count] tensor). Unlike clamping
// softmax probabilities before _Log, this keeps a non-zero gradient on
// confidently-wrong examples because it never rounds a probability to zero
// before differentiating.
VARP log_softmax(VARP logits) {
    auto max_logits = _ReduceMax(logits, {1}, true);
    auto shifted = logits - max_logits;
    auto log_sum_exp = _Log(_ReduceSum(_Exp(shifted), {1}, true));
    return shifted - log_sum_exp;
}

VARP temporal_logits(VARP raw, const Normalizer& normalizer,
                     const std::vector<VARP>& parameters) {
    auto mean = _Const(normalizer.mean.data(), {1, static_cast<int>(kTemporalChannels), 1, 1},
                       NCHW);
    auto inv_std = _Const(normalizer.inv_std.data(),
                          {1, static_cast<int>(kTemporalChannels), 1, 1}, NCHW);
    auto value = (raw - mean) * inv_std;

    // Pinned MNN 3.6.1 stores convolution weights as [out,in,kernelY,kernelX].
    // Time is NCHW H, hence [16,9,5,1] is a time-5/width-1 kernel.
    value = _Conv(parameters[0], parameters[1], _Convert(value, NC4HW4), SAME,
                  {1, 1}, {1, 1}, 1);
    value = _Convert(_Relu(value), NCHW);
    value = _Conv(parameters[2], parameters[3], _Convert(value, NC4HW4), SAME,
                  {1, 1}, {1, 1}, 1);
    value = _Convert(_Relu(value), NCHW);

    std::vector<int> bin_widths(kTemporalPoolBins,
                                static_cast<int>(kTemporalPoolBinWidth));
    auto time_bins = _Split(value, bin_widths, 2);
    std::vector<VARP> pooled;
    pooled.reserve(time_bins.size());
    for (const auto& bin : time_bins) {
        pooled.emplace_back(_ReduceMean(bin, {2, 3}, false));
    }
    auto ordered_features = _Concat(pooled, 1);
    auto hidden = _Relu(dense(ordered_features, parameters[4], parameters[5]));
    return dense(hidden, parameters[6], parameters[7]);
}

VARP temporal_forward(VARP raw, const Normalizer& normalizer,
                      const std::vector<VARP>& parameters,
                      std::uint32_t class_count) {
    (void)class_count;
    return _Softmax(temporal_logits(raw, normalizer, parameters), 1);
}

class TemporalModule final : public Module {
public:
    TemporalModule(std::uint32_t class_count, const Normalizer& normalizer,
                   std::uint32_t seed)
        : class_count_(class_count), normalizer_(normalizer) {
        DeterministicRandom random(seed);
        add_weight(xavier(&random, 16 * 9 * 5, 9 * 5, 16 * 5), {16, 9, 5, 1},
                   "temporal_conv1_weight");
        add_bias({16}, "temporal_conv1_bias");
        add_weight(xavier(&random, 16 * 16 * 5, 16 * 5, 16 * 5), {16, 16, 5, 1},
                   "temporal_conv2_weight");
        add_bias({16}, "temporal_conv2_bias");
        add_weight(xavier(&random, 32 * 64, 64, 32), {32, 64},
                   "temporal_dense1_weight");
        add_bias({1, 32}, "temporal_dense1_bias");
        add_weight(xavier(&random, class_count * 32, 32, class_count),
                   {static_cast<int>(class_count), 32}, "temporal_logits_weight");
        add_bias({1, static_cast<int>(class_count)}, "temporal_logits_bias");
        setName("ix64_temporal_v1");
        setType("Ix64TemporalClassifier");
    }

    std::vector<VARP> onForward(const std::vector<VARP>& inputs) override {
        if (inputs.size() != 1) {
            return {};
        }
        auto logits = temporal_logits(inputs[0], normalizer_, parameters_);
        // Output 0 (probabilities) is what forward() returns to every existing
        // caller (eval, export, predict); output 1 (logits) is additive and
        // used only by the training loss for a numerically stable
        // log-softmax cross-entropy.
        return {_Softmax(logits, 1), logits};
    }

    const std::vector<VARP>& local_parameters() const { return parameters_; }
    const std::vector<std::size_t>& weight_indices() const { return weight_indices_; }

private:
    void add_weight(std::vector<float> values, std::vector<int> shape,
                    const char* name) {
        auto parameter = _TrainableParam(values.data(), std::move(shape), NCHW);
        parameter->setName(name);
        weight_indices_.push_back(parameters_.size());
        parameters_.push_back(parameter);
        addParameter(parameter);
    }

    void add_bias(std::vector<int> shape, const char* name) {
        std::size_t count = 1;
        for (int dimension : shape) {
            count *= static_cast<std::size_t>(dimension);
        }
        std::vector<float> zeros(count, 0.0f);
        auto parameter = _TrainableParam(zeros.data(), std::move(shape), NCHW);
        parameter->setName(name);
        parameters_.push_back(parameter);
        addParameter(parameter);
    }

    std::uint32_t class_count_;
    Normalizer normalizer_;
    std::vector<VARP> parameters_;
    std::vector<std::size_t> weight_indices_;
};

using ModulePtr = std::shared_ptr<Module>;

ModulePtr module_ptr(Module* module) {
    return ModulePtr(module, [](Module* value) {
        if (value != nullptr) {
            Module::destroy(value);
        }
    });
}

std::vector<std::vector<float>> snapshot_parameters(
    const std::vector<VARP>& parameters) {
    Variable::prepareCompute(parameters);
    std::vector<std::vector<float>> snapshot;
    snapshot.reserve(parameters.size());
    for (const auto& parameter : parameters) {
        const auto* info = parameter->getInfo();
        const float* data = parameter->readMap<float>();
        if (info == nullptr || data == nullptr) {
            return {};
        }
        snapshot.emplace_back(data, data + info->size);
    }
    return snapshot;
}

bool restore_parameters(const std::vector<VARP>& parameters,
                        const std::vector<std::vector<float>>& snapshot) {
    if (parameters.size() != snapshot.size()) {
        return false;
    }
    for (std::size_t index = 0; index < parameters.size(); ++index) {
        const auto* info = parameters[index]->getInfo();
        if (info == nullptr || snapshot[index].size() != info->size) {
            return false;
        }
        auto replacement = _Const(snapshot[index].data(), info->dim, info->order,
                                  info->type);
        if (!parameters[index]->input(replacement)) {
            return false;
        }
        parameters[index].fix(VARP::TRAINABLE);
    }
    return true;
}

bool parameters_finite(const std::vector<VARP>& parameters) {
    auto values = snapshot_parameters(parameters);
    if (values.size() != parameters.size()) {
        return false;
    }
    for (const auto& parameter : values) {
        for (float value : parameter) {
            if (!finite(value)) {
                return false;
            }
        }
    }
    return true;
}

float parameter_delta_l2(const std::vector<std::vector<float>>& before,
                         const std::vector<std::vector<float>>& after) {
    if (before.size() != after.size()) {
        return std::numeric_limits<float>::quiet_NaN();
    }
    double sum = 0.0;
    for (std::size_t i = 0; i < before.size(); ++i) {
        if (before[i].size() != after[i].size()) {
            return std::numeric_limits<float>::quiet_NaN();
        }
        for (std::size_t j = 0; j < before[i].size(); ++j) {
            const double difference = static_cast<double>(after[i][j]) - before[i][j];
            sum += difference * difference;
        }
    }
    return static_cast<float>(std::sqrt(sum));
}

bool validate_config(const TemporalTrainConfig& config, std::string* error) {
    if (!valid_path(config.artifact_path)) {
        *error = "artifact_path must be a non-empty path of at most 1024 bytes";
        return false;
    }
    if (config.max_epochs == 0 || config.max_epochs > 50 || config.max_steps == 0 ||
        config.max_steps > 2000 || config.batch_size == 0 || config.batch_size > 32 ||
        config.patience == 0 || config.patience > 50 || config.max_duration_ms == 0 ||
        config.max_duration_ms > 600000) {
        *error = "training bounds exceed the temporal-v1 limits";
        return false;
    }
    if (!finite(config.learning_rate) || config.learning_rate <= 0.0f ||
        config.learning_rate > 0.1f || !finite(config.beta1) || config.beta1 < 0.0f ||
        config.beta1 >= 1.0f || !finite(config.beta2) || config.beta2 < 0.0f ||
        config.beta2 >= 1.0f || !finite(config.epsilon) || config.epsilon <= 0.0f ||
        config.epsilon > 0.01f || !finite(config.l2_weight_penalty) ||
        config.l2_weight_penalty < 0.0f || config.l2_weight_penalty > 0.1f) {
        *error = "optimizer configuration is outside finite temporal-v1 bounds";
        return false;
    }
    return true;
}

bool validate_dataset(const TemporalDataset& dataset, std::string* error) {
    if (dataset.class_count < kMinClasses || dataset.class_count > kMaxClasses) {
        *error = "class_count must be between 2 and 32";
        return false;
    }
    if (dataset.train.empty() || dataset.validation.empty() ||
        dataset.train.size() > kMaxExamplesPerSplit ||
        dataset.validation.size() > kMaxExamplesPerSplit) {
        *error = "train and validation must each contain 1..4096 samples";
        return false;
    }
    std::vector<std::uint32_t> train_counts(dataset.class_count, 0);
    std::vector<std::uint32_t> validation_counts(dataset.class_count, 0);
    const auto inspect = [&](const std::vector<TemporalSample>& samples,
                             std::vector<std::uint32_t>* counts,
                             const char* split) {
        for (const auto& sample : samples) {
            if (sample.values.size() != kTemporalValuesPerSample) {
                *error = std::string(split) + " sample does not have exactly 900 values";
                return false;
            }
            if (sample.label >= dataset.class_count) {
                *error = std::string(split) + " label is outside class_count";
                return false;
            }
            ++(*counts)[sample.label];
            for (float value : sample.values) {
                if (!finite(value) || std::abs(value) > kMaxAbsInput) {
                    *error = std::string(split) + " contains a non-finite or out-of-bound value";
                    return false;
                }
            }
        }
        return true;
    };
    if (!inspect(dataset.train, &train_counts, "train") ||
        !inspect(dataset.validation, &validation_counts, "validation")) {
        return false;
    }
    for (std::uint32_t label = 0; label < dataset.class_count; ++label) {
        if (train_counts[label] == 0 || validation_counts[label] == 0) {
            *error = "every class must occur in both train and validation";
            return false;
        }
    }
    return true;
}

Normalizer fit_normalizer(const std::vector<TemporalSample>& train) {
    Normalizer result;
    std::array<double, kTemporalChannels> mean{};
    std::array<double, kTemporalChannels> m2{};
    std::array<std::uint64_t, kTemporalChannels> count{};
    for (const auto& sample : train) {
        for (std::uint32_t channel = 0; channel < kTemporalChannels; ++channel) {
            for (std::uint32_t time = 0; time < kTemporalSamples; ++time) {
                const double value = sample.values[channel * kTemporalSamples + time];
                ++count[channel];
                const double delta = value - mean[channel];
                mean[channel] += delta / static_cast<double>(count[channel]);
                m2[channel] += delta * (value - mean[channel]);
            }
        }
    }
    for (std::uint32_t channel = 0; channel < kTemporalChannels; ++channel) {
        const double variance = m2[channel] / static_cast<double>(count[channel]);
        const double standard_deviation = std::sqrt(std::max(0.0, variance));
        result.mean[channel] = static_cast<float>(mean[channel]);
        result.inv_std[channel] =
            1.0f / std::max(kNormalizerFloor, static_cast<float>(standard_deviation));
    }
    return result;
}

VARP make_input(const std::vector<TemporalSample>& samples,
                const std::vector<std::size_t>& indices) {
    auto input = _Input({static_cast<int>(indices.size()),
                         static_cast<int>(kTemporalChannels),
                         static_cast<int>(kTemporalSamples), 1}, NCHW);
    float* destination = input->writeMap<float>();
    if (destination == nullptr) {
        return nullptr;
    }
    for (std::size_t i = 0; i < indices.size(); ++i) {
        std::memcpy(destination + i * kTemporalValuesPerSample,
                    samples[indices[i]].values.data(),
                    kTemporalValuesPerSample * sizeof(float));
    }
    return input;
}

// Applies opt-in train-time augmentation (time shift, amplitude scale,
// gaussian noise) to one raw [channels, samples] window and writes the
// result into `destination` (a buffer of kTemporalValuesPerSample floats).
// This must only ever be called for training windows: it is never wired
// into validation/test evaluation or the exported inference graph.
void augment_sample(const TemporalSample& sample, const TemporalTrainConfig& config,
                    DeterministicRandom* random, float* destination) {
    const int max_shift = static_cast<int>(config.augmentation_max_shift_samples);
    const int shift = max_shift <= 0
                          ? 0
                          : static_cast<int>(random->next_u32() % (2U * max_shift + 1U)) -
                                max_shift;
    const float scale = random->uniform(config.augmentation_min_amplitude_scale,
                                        config.augmentation_max_amplitude_scale);
    const float sigma = config.augmentation_noise_sigma;
    for (std::uint32_t channel = 0; channel < kTemporalChannels; ++channel) {
        const float* channel_values = sample.values.data() + channel * kTemporalSamples;
        float* channel_destination = destination + channel * kTemporalSamples;
        for (std::uint32_t time = 0; time < kTemporalSamples; ++time) {
            // Edge-padded shift: samples that would fall outside the window
            // repeat the nearest in-window edge value instead of introducing
            // a zero discontinuity.
            int source_time = static_cast<int>(time) - shift;
            source_time = std::max(0, std::min(static_cast<int>(kTemporalSamples) - 1,
                                               source_time));
            float value = channel_values[source_time] * scale;
            if (sigma > 0.0f) {
                value += random->gaussian() * sigma;
            }
            channel_destination[time] = value;
        }
    }
}

// Same contract as make_input, but applies augment_sample per training
// window first when config.augmentation_enabled is set. `random` is the
// caller-owned augmentation RNG stream, seeded deterministically from
// config.seed and advanced across calls so the whole run is reproducible.
VARP make_training_input(const std::vector<TemporalSample>& samples,
                         const std::vector<std::size_t>& indices,
                         const TemporalTrainConfig& config, DeterministicRandom* random) {
    if (!config.augmentation_enabled) {
        return make_input(samples, indices);
    }
    auto input = _Input({static_cast<int>(indices.size()),
                         static_cast<int>(kTemporalChannels),
                         static_cast<int>(kTemporalSamples), 1}, NCHW);
    float* destination = input->writeMap<float>();
    if (destination == nullptr) {
        return nullptr;
    }
    for (std::size_t i = 0; i < indices.size(); ++i) {
        augment_sample(samples[indices[i]], config, random,
                       destination + i * kTemporalValuesPerSample);
    }
    return input;
}

VARP supervised_loss(VARP logits, const std::vector<TemporalSample>& samples,
                     const std::vector<std::size_t>& indices,
                     const std::vector<float>& class_weights,
                     const TemporalModule& module, float l2_penalty) {
    const std::size_t class_count = class_weights.size();
    std::vector<float> one_hot(indices.size() * class_count, 0.0f);
    std::vector<float> example_weights(indices.size(), 1.0f);
    float weight_sum = 0.0f;
    for (std::size_t i = 0; i < indices.size(); ++i) {
        const auto label = samples[indices[i]].label;
        one_hot[i * class_count + label] = 1.0f;
        example_weights[i] = class_weights[label];
        weight_sum += example_weights[i];
    }
    auto target = _Const(one_hot.data(),
                         {static_cast<int>(indices.size()), static_cast<int>(class_count)},
                         NCHW);
    auto weights = _Const(example_weights.data(), {static_cast<int>(indices.size())}, NCHW);
    // Numerically stable cross-entropy from logits: -sum(target * log_softmax(logits)).
    // Unlike clamping softmax probabilities with _Maximum(p, eps) before _Log, this
    // never saturates to a zero gradient on confidently-wrong examples.
    auto log_probabilities = log_softmax(logits);
    auto per_example = _Scalar(-1.0f) * _ReduceSum(log_probabilities * target, {1});
    auto loss = _ReduceSum(per_example * weights, {}) / _Scalar(weight_sum);
    if (l2_penalty > 0.0f) {
        VARP squared_weights;
        for (std::size_t index : module.weight_indices()) {
            auto term = _ReduceSum(_Square(module.local_parameters()[index]), {});
            squared_weights = squared_weights == nullptr ? term : squared_weights + term;
        }
        loss = loss + _Scalar(0.5f * l2_penalty) * squared_weights;
    }
    return loss;
}

struct Evaluation {
    bool ok = false;
    bool was_cancelled = false;
    bool timed_out = false;
    float loss = 0.0f;
    float accuracy = 0.0f;
};

Evaluation evaluate(Module* model, const std::vector<TemporalSample>& samples,
                    std::uint32_t class_count,
                    const TemporalTrainConfig* cancellation_config = nullptr,
                    std::chrono::steady_clock::time_point deadline =
                        std::chrono::steady_clock::time_point::max()) {
    Evaluation result;
    double total_loss = 0.0;
    std::uint32_t correct = 0;
    for (std::size_t index = 0; index < samples.size(); ++index) {
        if (cancellation_config != nullptr && cancelled(*cancellation_config)) {
            result.was_cancelled = true;
            return result;
        }
        if (std::chrono::steady_clock::now() >= deadline) {
            result.timed_out = true;
            return result;
        }
        auto input = make_input(samples, {index});
        if (input == nullptr) {
            return result;
        }
        auto probabilities = model->forward(input);
        const auto* info = probabilities == nullptr ? nullptr : probabilities->getInfo();
        const float* data = probabilities == nullptr ? nullptr : probabilities->readMap<float>();
        if (info == nullptr || data == nullptr || info->dim.size() != 2 ||
            info->dim[0] != 1 || info->dim[1] != static_cast<int>(class_count) ||
            info->size != class_count) {
            return result;
        }
        std::uint32_t predicted = 0;
        for (std::uint32_t label = 0; label < class_count; ++label) {
            if (!finite(data[label]) || data[label] < 0.0f || data[label] > 1.0001f) {
                return result;
            }
            if (data[label] > data[predicted]) {
                predicted = label;
            }
        }
        total_loss -= std::log(std::max(kProbabilityFloor, data[samples[index].label]));
        correct += predicted == samples[index].label ? 1U : 0U;
    }
    result.loss = static_cast<float>(total_loss / samples.size());
    result.accuracy = static_cast<float>(correct) / static_cast<float>(samples.size());
    result.ok = finite(result.loss) && finite(result.accuracy);
    return result;
}

std::vector<VARP> frozen_parameters(const std::vector<VARP>& parameters) {
    std::vector<VARP> result;
    result.reserve(parameters.size());
    Variable::prepareCompute(parameters);
    for (const auto& parameter : parameters) {
        const auto* info = parameter->getInfo();
        const void* values = parameter->readMap<void>();
        if (info == nullptr || values == nullptr) {
            return {};
        }
        result.emplace_back(_Const(values, info->dim, info->order, info->type));
    }
    return result;
}

bool compare_probabilities_one(Module* trained, Module* exported,
                               const TemporalSample& sample, std::uint32_t class_count,
                               std::size_t sample_index, const char* split_name,
                               std::string* error) {
    auto trained_input = make_input({sample}, {0});
    auto exported_input = make_input({sample}, {0});
    if (trained_input == nullptr || exported_input == nullptr) {
        *error = "export parity check: could not materialize a window input";
        return false;
    }
    auto trained_output = trained->forward(trained_input);
    auto exported_output = exported->forward(exported_input);
    const auto* expected_info =
        trained_output == nullptr ? nullptr : trained_output->getInfo();
    const auto* actual_info =
        exported_output == nullptr ? nullptr : exported_output->getInfo();
    const float* expected = trained_output == nullptr ? nullptr : trained_output->readMap<float>();
    const float* actual = exported_output == nullptr ? nullptr : exported_output->readMap<float>();
    if (expected_info == nullptr || actual_info == nullptr || expected == nullptr ||
        actual == nullptr || expected_info->size != class_count ||
        actual_info->size != class_count) {
        *error = std::string("export parity check: ") + split_name + " window " +
                std::to_string(sample_index) + " produced no comparable output";
        return false;
    }
    for (std::uint32_t label = 0; label < class_count; ++label) {
        if (!finite(expected[label]) || !finite(actual[label]) ||
            std::abs(expected[label] - actual[label]) > kExportTolerance) {
            *error = std::string("export parity check: ") + split_name + " window " +
                    std::to_string(sample_index) + " class " + std::to_string(label) +
                    " diverged: trained=" + std::to_string(expected[label]) +
                    " exported=" + std::to_string(actual[label]) +
                    " tolerance=" + std::to_string(kExportTolerance);
            return false;
        }
    }
    return true;
}

// Checks export/reload parity across every validation window (never
// optional: this is the split the model was selected on) and, when cheap
// enough, every train window too. A single stale/mismatched window is
// enough to hide a real export bug, so this intentionally does not sample.
bool compare_probabilities(Module* trained, Module* exported,
                           const TemporalDataset& dataset, std::uint32_t class_count,
                           std::string* error) {
    for (std::size_t index = 0; index < dataset.validation.size(); ++index) {
        if (!compare_probabilities_one(trained, exported, dataset.validation[index],
                                       class_count, index, "validation", error)) {
            return false;
        }
    }
    if (dataset.train.size() <= kExportParityMaxTrainSamples) {
        for (std::size_t index = 0; index < dataset.train.size(); ++index) {
            if (!compare_probabilities_one(trained, exported, dataset.train[index],
                                           class_count, index, "train", error)) {
                return false;
            }
        }
    }
    return true;
}

bool save_inference_artifact(const std::string& path, TemporalModule* model,
                             const Normalizer& normalizer, std::uint32_t class_count,
                             const TemporalDataset& verification_dataset,
                             std::string* error) {
    if (file_exists(path)) {
        *error = "artifact_path already exists; immutable artifacts are never overwritten";
        return false;
    }
    const std::string temporary_path = path + ".tmp";
    if (file_exists(temporary_path)) {
        *error = "temporary artifact path already exists";
        return false;
    }
    auto constants = frozen_parameters(model->local_parameters());
    if (constants.size() != model->local_parameters().size()) {
        *error = "could not freeze trained parameters";
        return false;
    }
    auto input = _Input({1, static_cast<int>(kTemporalChannels),
                         static_cast<int>(kTemporalSamples), 1}, NCHW);
    input->setName("motion_raw_nchw");
    auto output = temporal_forward(input, normalizer, constants, class_count);
    output->setName("probabilities");
    if (!MNN::Train::Transformer::turnModelToInfer()->onExecute({output})) {
        *error = "MNN failed to convert the trained graph to inference form";
        return false;
    }
    Variable::save({output}, temporary_path.c_str());
    bool created_temporary = file_exists(temporary_path);
    if (!created_temporary) {
        *error = "MNN did not create the inference artifact";
        return false;
    }
    auto reloaded = module_ptr(Module::load({"motion_raw_nchw"}, {"probabilities"},
                                            temporary_path.c_str()));
    if (!reloaded) {
        std::remove(temporary_path.c_str());
        *error = "reloaded inference artifact could not be loaded";
        return false;
    }
    if (!compare_probabilities(model, reloaded.get(), verification_dataset, class_count,
                               error)) {
        std::remove(temporary_path.c_str());
        return false;
    }
    if (std::rename(temporary_path.c_str(), path.c_str()) != 0) {
        std::remove(temporary_path.c_str());
        *error = "could not atomically finalize the inference artifact";
        return false;
    }
    return true;
}

std::uint32_t infer_class_count(Module* module) {
    if (module == nullptr || module->getInfo() == nullptr ||
        module->getInfo()->inputs.size() != 1) {
        return 0;
    }
    const auto& input_dimensions = module->getInfo()->inputs[0].dim;
    if (input_dimensions.size() != 4 || input_dimensions[1] != 9 ||
        input_dimensions[2] != 100 || input_dimensions[3] != 1) {
        return 0;
    }
    auto input = _Input({1, 9, 100, 1}, NCHW);
    float* input_data = input->writeMap<float>();
    if (input_data == nullptr) {
        return 0;
    }
    std::fill(input_data, input_data + kTemporalValuesPerSample, 0.0f);
    auto output = module->forward(input);
    const auto* output_info = output == nullptr ? nullptr : output->getInfo();
    const float* output_data = output == nullptr ? nullptr : output->readMap<float>();
    if (output_info == nullptr || output_data == nullptr) {
        return 0;
    }
    const auto& dimensions = output_info->dim;
    if (dimensions.size() != 2 || dimensions[0] != 1 || dimensions[1] < 2 ||
        dimensions[1] > static_cast<int>(kMaxClasses)) {
        return 0;
    }
    return static_cast<std::uint32_t>(dimensions[1]);
}

TemporalStatus load_artifact_in_current_scope(const std::string& artifact_path,
                                              ModulePtr* inference,
                                              std::uint32_t* class_count,
                                              std::string* error) {
    const auto fail = [&](const std::string& message) {
        if (error != nullptr) {
            *error = message;
        }
        return TemporalStatus::kModelLoadFailure;
    };
    if (!valid_path(artifact_path) || !file_exists(artifact_path)) {
        return fail("artifact path is invalid or unreadable");
    }
    auto candidate = module_ptr(Module::load({"motion_raw_nchw"}, {"probabilities"},
                                             artifact_path.c_str()));
    const std::uint32_t classes = infer_class_count(candidate.get());
    if (!candidate || classes == 0) {
        return fail("artifact does not expose temporal-v1 input/output shapes");
    }
    *inference = std::move(candidate);
    *class_count = classes;
    if (error != nullptr) {
        error->clear();
    }
    return TemporalStatus::kOk;
}

}  // namespace

struct TemporalTrainer::Impl {
    Impl() {
        MNN::BackendConfig backend_config;
        executor = MNN::Express::Executor::newExecutor(MNN_FORWARD_CPU,
                                                       backend_config, 2);
    }

    ~Impl() {
        if (executor) {
            MNN::Express::ExecutorScope scope(executor);
            inference.reset();
        }
    }

    // Declared before inference so the executor outlives the loaded module.
    std::shared_ptr<MNN::Express::Executor> executor;
    ModulePtr inference;
    std::uint32_t class_count = 0;
};

TemporalTrainer::TemporalTrainer() : impl_(std::make_unique<Impl>()) {}
TemporalTrainer::~TemporalTrainer() = default;
TemporalTrainer::TemporalTrainer(TemporalTrainer&&) noexcept = default;
TemporalTrainer& TemporalTrainer::operator=(TemporalTrainer&&) noexcept = default;

TemporalTrainResult TemporalTrainer::train(const TemporalDataset& dataset,
                                           const TemporalTrainConfig& config) {
    TemporalTrainResult result;
    if (!impl_ || !impl_->executor) {
        result.status = TemporalStatus::kNotReady;
        result.error = "dedicated MNN CPU executor creation failed";
        return result;
    }
    MNN::Express::ExecutorScope executor_scope(impl_->executor);
    if (!validate_config(config, &result.error) || !validate_dataset(dataset, &result.error)) {
        result.status = TemporalStatus::kInvalidArgument;
        return result;
    }
    if (file_exists(config.artifact_path) || file_exists(config.artifact_path + ".tmp")) {
        result.status = TemporalStatus::kPersistenceFailure;
        result.error = "artifact or temporary path already exists";
        return result;
    }
    const auto started = std::chrono::steady_clock::now();
    const auto deadline = started + std::chrono::milliseconds(config.max_duration_ms);

    const Normalizer normalizer = fit_normalizer(dataset.train);
    result.channel_mean.assign(normalizer.mean.begin(), normalizer.mean.end());
    result.channel_inv_std.assign(normalizer.inv_std.begin(), normalizer.inv_std.end());

    auto model = std::make_shared<TemporalModule>(dataset.class_count, normalizer, config.seed);
    const auto initial_parameters = snapshot_parameters(model->local_parameters());
    if (initial_parameters.size() != model->local_parameters().size()) {
        result.status = TemporalStatus::kNumericalFailure;
        result.error = "could not read initialized parameters";
        return result;
    }

    std::unique_ptr<MNN::Train::ParameterOptimizer> optimizer(
        MNN::Train::ParameterOptimizer::createADAM(
            model, config.learning_rate, config.beta1, config.beta2, 0.0f,
            config.epsilon, MNN::Train::ParameterOptimizer::L2));
    if (!optimizer) {
        result.status = TemporalStatus::kOptimizationFailure;
        result.error = "MNN ADAM optimizer creation failed";
        return result;
    }

    auto initial_train =
        evaluate(model.get(), dataset.train, dataset.class_count, &config, deadline);
    auto initial_validation =
        evaluate(model.get(), dataset.validation, dataset.class_count, &config, deadline);
    if (initial_train.was_cancelled || initial_validation.was_cancelled) {
        result.status = TemporalStatus::kCancelled;
        result.error = "training cancelled during initial evaluation";
        return result;
    }
    if (initial_train.timed_out || initial_validation.timed_out) {
        result.status = TemporalStatus::kTimeLimit;
        result.error = "training exceeded max_duration_ms during initial evaluation";
        return result;
    }
    if (!initial_train.ok || !initial_validation.ok) {
        result.status = TemporalStatus::kNumericalFailure;
        result.error = "initial inference produced invalid values";
        return result;
    }
    result.initial_train_loss = initial_train.loss;
    result.initial_validation_loss = initial_validation.loss;

    std::vector<std::uint32_t> class_counts(dataset.class_count, 0);
    for (const auto& sample : dataset.train) {
        ++class_counts[sample.label];
    }
    std::vector<float> class_weights(dataset.class_count, 1.0f);
    for (std::uint32_t label = 0; label < dataset.class_count; ++label) {
        class_weights[label] = static_cast<float>(dataset.train.size()) /
                               static_cast<float>(dataset.class_count * class_counts[label]);
    }

    std::vector<std::size_t> order(dataset.train.size());
    std::iota(order.begin(), order.end(), 0);
    DeterministicRandom shuffle_random(config.seed ^ 0xa511e9b3U);
    // Separate RNG stream from shuffling so enabling/disabling augmentation
    // never perturbs the shuffle order (and vice versa), while both remain
    // deterministic from the same config.seed.
    DeterministicRandom augmentation_random(config.seed ^ 0x5bd1e995U);
    result.augmentation_applied = config.augmentation_enabled;
    result.augmentation_seed = config.seed;
    std::vector<std::vector<float>> best_parameters;
    float best_validation_loss = std::numeric_limits<float>::infinity();
    float best_validation_accuracy = 0.0f;
    std::uint32_t stale_epochs = 0;
    for (std::uint32_t epoch = 0;
         epoch < config.max_epochs && result.update_count < config.max_steps; ++epoch) {
        for (std::size_t i = order.size(); i > 1; --i) {
            const std::size_t j = shuffle_random.next_u32() % i;
            std::swap(order[i - 1], order[j]);
        }
        double epoch_loss = 0.0;
        std::size_t epoch_examples = 0;
        for (std::size_t begin = 0;
             begin < order.size() && result.update_count < config.max_steps;
             begin += config.batch_size) {
            if (cancelled(config)) {
                result.status = TemporalStatus::kCancelled;
                result.error = "training cancelled before the next update";
                return result;
            }
            const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - started);
            if (static_cast<std::uint64_t>(elapsed.count()) >= config.max_duration_ms) {
                result.status = TemporalStatus::kTimeLimit;
                result.error = "training exceeded max_duration_ms";
                return result;
            }
            const std::size_t end = std::min(order.size(), begin + config.batch_size);
            std::vector<std::size_t> indices(order.begin() + begin, order.begin() + end);
            auto input = make_training_input(dataset.train, indices, config,
                                             &augmentation_random);
            auto forward_outputs = input == nullptr
                                       ? std::vector<VARP>{}
                                       : model->onForward({input});
            if (forward_outputs.size() != 2 || forward_outputs[1] == nullptr) {
                result.status = TemporalStatus::kOptimizationFailure;
                result.error = "MNN forward graph creation failed";
                return result;
            }
            auto logits = forward_outputs[1];
            auto loss = supervised_loss(logits, dataset.train, indices, class_weights,
                                        *model, config.l2_weight_penalty);
            const auto* loss_info = loss == nullptr ? nullptr : loss->getInfo();
            const float* loss_data = loss == nullptr ? nullptr : loss->readMap<float>();
            if (loss_info == nullptr || loss_data == nullptr || loss_info->size != 1) {
                result.status = TemporalStatus::kOptimizationFailure;
                result.error = "MNN could not materialize the scalar supervised loss";
                return result;
            }
            const float batch_loss = loss_data[0];
            if (!finite(batch_loss)) {
                result.status = TemporalStatus::kNumericalFailure;
                result.error = "training loss became non-finite";
                return result;
            }
            if (!optimizer->step(loss)) {
                result.status = TemporalStatus::kOptimizationFailure;
                result.error = "MNN optimizer produced no parameter update";
                return result;
            }
            ++result.update_count;
            if (!parameters_finite(model->local_parameters())) {
                result.status = TemporalStatus::kNumericalFailure;
                result.error = "trained parameters became non-finite";
                return result;
            }
            epoch_loss += static_cast<double>(batch_loss) * indices.size();
            epoch_examples += indices.size();
        }

        ++result.epochs_completed;
        result.final_train_loss = static_cast<float>(epoch_loss / epoch_examples);
        auto validation =
            evaluate(model.get(), dataset.validation, dataset.class_count, &config, deadline);
        if (validation.was_cancelled) {
            result.status = TemporalStatus::kCancelled;
            result.error = "training cancelled during validation";
            return result;
        }
        if (validation.timed_out) {
            result.status = TemporalStatus::kTimeLimit;
            result.error = "training exceeded max_duration_ms during validation";
            return result;
        }
        if (!validation.ok) {
            result.status = TemporalStatus::kNumericalFailure;
            result.error = "validation inference produced invalid values";
            return result;
        }
        if (validation.loss + 1.0e-6f < best_validation_loss) {
            best_validation_loss = validation.loss;
            best_validation_accuracy = validation.accuracy;
            best_parameters = snapshot_parameters(model->local_parameters());
            stale_epochs = 0;
        } else {
            ++stale_epochs;
        }
        if (config.on_progress) {
            try {
                config.on_progress({result.epochs_completed, result.update_count,
                                    result.final_train_loss, validation.loss,
                                    validation.accuracy});
            } catch (...) {
                // Progress is observational and cannot alter the training result.
            }
        }
        if (stale_epochs >= config.patience) {
            break;
        }
    }

    if (best_parameters.empty() ||
        !restore_parameters(model->local_parameters(), best_parameters)) {
        result.status = TemporalStatus::kOptimizationFailure;
        result.error = "no valid best-validation checkpoint was available";
        return result;
    }
    const auto final_parameters = snapshot_parameters(model->local_parameters());
    result.weight_delta_l2 = parameter_delta_l2(initial_parameters, final_parameters);
    if (!finite(result.weight_delta_l2) || result.weight_delta_l2 <= 0.0f ||
        result.update_count == 0) {
        result.status = TemporalStatus::kOptimizationFailure;
        result.error = "optimizer completed without a finite non-zero weight change";
        return result;
    }
    auto final_train = evaluate(model.get(), dataset.train, dataset.class_count, &config,
                                deadline);
    if (final_train.was_cancelled) {
        result.status = TemporalStatus::kCancelled;
        result.error = "training cancelled during final checkpoint evaluation";
        return result;
    }
    if (final_train.timed_out) {
        result.status = TemporalStatus::kTimeLimit;
        result.error = "training exceeded max_duration_ms during final checkpoint evaluation";
        return result;
    }
    if (!final_train.ok) {
        result.status = TemporalStatus::kNumericalFailure;
        result.error = "final checkpoint inference produced invalid values";
        return result;
    }
    result.final_train_loss = final_train.loss;
    result.best_validation_loss = best_validation_loss;
    result.best_validation_accuracy = best_validation_accuracy;
    if (cancelled(config)) {
        result.status = TemporalStatus::kCancelled;
        result.error = "training cancelled before artifact export";
        return result;
    }
    if (std::chrono::steady_clock::now() >= deadline) {
        result.status = TemporalStatus::kTimeLimit;
        result.error = "training exceeded max_duration_ms before artifact export";
        return result;
    }
    if (!save_inference_artifact(config.artifact_path, model.get(), normalizer,
                                 dataset.class_count, dataset, &result.error)) {
        result.status = TemporalStatus::kPersistenceFailure;
        return result;
    }
    const auto discard_owned_artifact = [&]() {
        std::remove(config.artifact_path.c_str());
    };
    if (cancelled(config)) {
        discard_owned_artifact();
        result.status = TemporalStatus::kCancelled;
        result.error = "training cancelled during artifact export";
        return result;
    }
    if (std::chrono::steady_clock::now() >= deadline) {
        discard_owned_artifact();
        result.status = TemporalStatus::kTimeLimit;
        result.error = "training exceeded max_duration_ms during artifact export";
        return result;
    }
    std::string load_error;
    const auto load_status = load_artifact_in_current_scope(
        config.artifact_path, &impl_->inference, &impl_->class_count, &load_error);
    if (load_status != TemporalStatus::kOk) {
        discard_owned_artifact();
        result.status = load_status;
        result.error = "final artifact reload failed: " + load_error;
        return result;
    }
    const bool cancelled_before_publish = cancelled(config);
    const bool timed_out_before_publish =
        std::chrono::steady_clock::now() >= deadline;
    if (cancelled_before_publish || timed_out_before_publish) {
        impl_->inference.reset();
        impl_->class_count = 0;
        discard_owned_artifact();
        result.status = cancelled_before_publish ? TemporalStatus::kCancelled
                                                 : TemporalStatus::kTimeLimit;
        result.error = result.status == TemporalStatus::kCancelled
                           ? "training cancelled before publishing the artifact"
                           : "training exceeded max_duration_ms before publishing the artifact";
        return result;
    }
    result.status = TemporalStatus::kOk;
    result.artifact_path = config.artifact_path;
    return result;
}

TemporalStatus TemporalTrainer::load_artifact(const std::string& artifact_path,
                                              std::string* error) {
    if (!impl_ || !impl_->executor) {
        if (error != nullptr) {
            *error = "dedicated MNN CPU executor creation failed";
        }
        return TemporalStatus::kNotReady;
    }
    MNN::Express::ExecutorScope executor_scope(impl_->executor);
    return load_artifact_in_current_scope(artifact_path, &impl_->inference,
                                          &impl_->class_count, error);
}

TemporalPrediction TemporalTrainer::predict_raw(
    const std::vector<float>& raw_values) const {
    TemporalPrediction result;
    if (!impl_ || !impl_->executor) {
        result.status = TemporalStatus::kNotReady;
        result.error = "dedicated MNN CPU executor creation failed";
        return result;
    }
    MNN::Express::ExecutorScope executor_scope(impl_->executor);
    if (!impl_->inference || impl_->class_count == 0) {
        result.error = "no temporal inference artifact is loaded";
        return result;
    }
    if (raw_values.size() != kTemporalValuesPerSample) {
        result.status = TemporalStatus::kInvalidArgument;
        result.error = "raw input must contain exactly 900 channel-major values";
        return result;
    }
    for (float value : raw_values) {
        if (!finite(value) || std::abs(value) > kMaxAbsInput) {
            result.status = TemporalStatus::kInvalidArgument;
            result.error = "raw input contains a non-finite or out-of-bound value";
            return result;
        }
    }
    TemporalSample sample;
    sample.values = raw_values;
    auto input = make_input({sample}, {0});
    auto output = input == nullptr ? nullptr : impl_->inference->forward(input);
    const auto* output_info = output == nullptr ? nullptr : output->getInfo();
    const float* probabilities = output == nullptr ? nullptr : output->readMap<float>();
    if (output_info == nullptr || probabilities == nullptr ||
        output_info->size != impl_->class_count) {
        result.status = TemporalStatus::kNumericalFailure;
        result.error = "MNN inference failed";
        return result;
    }
    result.probabilities.assign(probabilities, probabilities + impl_->class_count);
    result.predicted_class = 0;
    float sum = 0.0f;
    for (std::uint32_t label = 0; label < impl_->class_count; ++label) {
        const float probability = result.probabilities[label];
        if (!finite(probability) || probability < 0.0f || probability > 1.0001f) {
            result.status = TemporalStatus::kNumericalFailure;
            result.error = "MNN inference returned invalid probabilities";
            result.probabilities.clear();
            return result;
        }
        sum += probability;
        if (probability > result.probabilities[result.predicted_class]) {
            result.predicted_class = label;
        }
    }
    if (!finite(sum) || std::abs(sum - 1.0f) > 0.01f) {
        result.status = TemporalStatus::kNumericalFailure;
        result.error = "MNN inference probabilities do not sum to one";
        result.probabilities.clear();
        return result;
    }
    result.status = TemporalStatus::kOk;
    return result;
}

bool TemporalTrainer::ready() const noexcept {
    return impl_->inference != nullptr && impl_->class_count != 0;
}

std::uint32_t TemporalTrainer::class_count() const noexcept {
    return impl_->class_count;
}

}  // namespace ix64::learning
