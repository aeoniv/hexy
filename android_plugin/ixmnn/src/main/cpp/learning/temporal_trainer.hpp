#pragma once

#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <vector>

namespace ix64::learning {

constexpr std::uint32_t kTemporalSchemaVersion = 1;
constexpr std::uint32_t kTemporalChannels = 9;
constexpr std::uint32_t kTemporalSamples = 100;
constexpr std::uint32_t kTemporalValuesPerSample =
    kTemporalChannels * kTemporalSamples;

enum class TemporalStatus : std::uint32_t {
    kOk = 0,
    kInvalidArgument,
    kCancelled,
    kTimeLimit,
    kNumericalFailure,
    kOptimizationFailure,
    kPersistenceFailure,
    kModelLoadFailure,
    kNotReady,
};

struct TemporalSample {
    // NCHW without the batch dimension: [9, 100, 1], channel-major.
    std::vector<float> values;
    std::uint32_t label = 0;
};

struct TemporalDataset {
    // These are the only examples visible to the trainer. A final test set has no
    // representation in this API and must remain sealed by the caller.
    std::vector<TemporalSample> train;
    std::vector<TemporalSample> validation;
    std::uint32_t class_count = 0;
};

struct TemporalProgress {
    std::uint32_t epoch = 0;
    std::uint32_t update_count = 0;
    float train_loss = 0.0f;
    float validation_loss = 0.0f;
    float validation_accuracy = 0.0f;
};

struct TemporalTrainConfig {
    // A new, non-existing path for the serialized inference .mnn artifact.
    // The file accepts raw [B,9,100,1] input and embeds the fitted normalizer.
    std::string artifact_path;
    std::uint32_t seed = 1;
    std::uint32_t max_epochs = 50;
    std::uint32_t max_steps = 2000;
    std::uint32_t batch_size = 8;
    std::uint32_t patience = 5;
    std::uint64_t max_duration_ms = 120000;
    float learning_rate = 0.001f;
    float beta1 = 0.9f;
    float beta2 = 0.999f;
    float epsilon = 1.0e-8f;
    float l2_weight_penalty = 0.0001f;
    // Train-time-only augmentation. Default-off, so existing behavior and
    // artifact hashes are unchanged unless a caller opts in. Never applied to
    // validation or held-out test windows. When enabled, augmentation draws
    // are deterministic from `seed` (recorded on the result) so a run is
    // reproducible.
    bool augmentation_enabled = false;
    // Uniform random time shift applied to each augmented training window, in
    // samples, drawn from [-augmentation_max_shift_samples, +max]. Samples
    // that shift out of the window are filled from the nearest in-window
    // edge value (edge padding), not zero, to avoid injecting a discontinuity.
    std::uint32_t augmentation_max_shift_samples = 5;
    // Per-window amplitude scale drawn uniformly from
    // [augmentation_min_amplitude_scale, augmentation_max_amplitude_scale].
    float augmentation_min_amplitude_scale = 0.9f;
    float augmentation_max_amplitude_scale = 1.1f;
    // Standard deviation of additive zero-mean Gaussian noise applied
    // per-sample after the shift/scale, in raw (pre-normalization) units.
    float augmentation_noise_sigma = 0.0f;
    std::function<bool()> is_cancelled;
    std::function<void(const TemporalProgress&)> on_progress;
};

struct TemporalTrainResult {
    TemporalStatus status = TemporalStatus::kInvalidArgument;
    std::string error;
    std::uint32_t epochs_completed = 0;
    // Number of successful ParameterOptimizer::step calls.
    std::uint32_t update_count = 0;
    float initial_train_loss = 0.0f;
    float initial_validation_loss = 0.0f;
    float best_validation_loss = 0.0f;
    float best_validation_accuracy = 0.0f;
    float final_train_loss = 0.0f;
    float weight_delta_l2 = 0.0f;
    std::vector<float> channel_mean;
    std::vector<float> channel_inv_std;
    // Actual serialized inference .mnn path, populated only on success.
    std::string artifact_path;
    // Whether train-time augmentation was applied, and the seed its
    // deterministic draws were derived from (config.seed), so a run can be
    // reproduced or audited even though augmentation itself never touches
    // validation/test data or the exported artifact's semantics.
    bool augmentation_applied = false;
    std::uint32_t augmentation_seed = 0;
};

struct TemporalPrediction {
    TemporalStatus status = TemporalStatus::kNotReady;
    std::string error;
    std::vector<float> probabilities;
    std::uint32_t predicted_class = 0;
};

class TemporalTrainer final {
public:
    TemporalTrainer();
    ~TemporalTrainer();
    TemporalTrainer(TemporalTrainer&&) noexcept;
    TemporalTrainer& operator=(TemporalTrainer&&) noexcept;
    TemporalTrainer(const TemporalTrainer&) = delete;
    TemporalTrainer& operator=(const TemporalTrainer&) = delete;

    TemporalTrainResult train(const TemporalDataset& dataset,
                              const TemporalTrainConfig& config);
    TemporalStatus load_artifact(const std::string& artifact_path,
                                 std::string* error = nullptr);
    TemporalPrediction predict_raw(const std::vector<float>& raw_values) const;
    bool ready() const noexcept;
    std::uint32_t class_count() const noexcept;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

}  // namespace ix64::learning
