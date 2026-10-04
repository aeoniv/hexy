#include "temporal_job.hpp"

#include <atomic>
#include <functional>
#include <memory>
#include <utility>

namespace ix64::learning {

struct TemporalJob::Impl {
    Impl(TemporalDataset input_dataset, TemporalTrainConfig input_config)
        : dataset(std::move(input_dataset)), config(std::move(input_config)),
          cancellation(std::make_shared<std::atomic_bool>(false)) {
        auto caller_cancellation = std::move(config.is_cancelled);
        const auto internal_cancellation = cancellation;
        config.is_cancelled =
            [internal_cancellation,
             caller_cancellation = std::move(caller_cancellation)]() mutable {
                if (internal_cancellation->load(std::memory_order_acquire)) {
                    return true;
                }
                return caller_cancellation ? caller_cancellation() : false;
            };
    }

    TemporalDataset dataset;
    TemporalTrainConfig config;
    std::shared_ptr<std::atomic_bool> cancellation;
    std::atomic_bool started{false};
};

TemporalJob::TemporalJob(TemporalDataset dataset, TemporalTrainConfig config)
    : impl_(std::make_unique<Impl>(std::move(dataset), std::move(config))) {}

TemporalJob::~TemporalJob() {
    cancel();
}

TemporalJob::TemporalJob(TemporalJob&&) noexcept = default;

TemporalJob& TemporalJob::operator=(TemporalJob&& other) noexcept {
    if (this != &other) {
        cancel();
        impl_ = std::move(other.impl_);
    }
    return *this;
}

TemporalTrainResult TemporalJob::run() {
    TemporalTrainResult result;
    if (!impl_) {
        result.status = TemporalStatus::kInvalidArgument;
        result.error = "cannot run a moved-from temporal job";
        return result;
    }
    bool expected = false;
    if (!impl_->started.compare_exchange_strong(expected, true,
                                                std::memory_order_acq_rel,
                                                std::memory_order_acquire)) {
        result.status = TemporalStatus::kInvalidArgument;
        result.error = "temporal job run() may be called exactly once";
        return result;
    }
    if (impl_->cancellation->load(std::memory_order_acquire)) {
        result.status = TemporalStatus::kCancelled;
        result.error = "temporal job was cancelled before run() started";
        return result;
    }
    TemporalTrainer trainer;
    return trainer.train(impl_->dataset, impl_->config);
}

void TemporalJob::cancel() noexcept {
    if (impl_ && impl_->cancellation) {
        impl_->cancellation->store(true, std::memory_order_release);
    }
}

bool TemporalJob::cancellation_requested() const noexcept {
    return impl_ && impl_->cancellation &&
           impl_->cancellation->load(std::memory_order_acquire);
}

}  // namespace ix64::learning
