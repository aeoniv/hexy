#pragma once

#include "temporal_trainer.hpp"

#include <memory>

namespace ix64::learning {

// Thread-safe run-once and cancellation boundary for a JNI-owned training job.
// The owner must not move or destroy this object until run() returns. Destruction
// requests cancellation but intentionally does not join an external worker thread.
class TemporalJob final {
public:
    TemporalJob(TemporalDataset dataset, TemporalTrainConfig config);
    ~TemporalJob();
    TemporalJob(TemporalJob&&) noexcept;
    TemporalJob& operator=(TemporalJob&&) noexcept;
    TemporalJob(const TemporalJob&) = delete;
    TemporalJob& operator=(const TemporalJob&) = delete;

    // Runs training on the calling thread. A second or concurrent call fails
    // with kInvalidArgument and cannot start another optimization.
    TemporalTrainResult run();
    void cancel() noexcept;
    bool cancellation_requested() const noexcept;

private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

}  // namespace ix64::learning
