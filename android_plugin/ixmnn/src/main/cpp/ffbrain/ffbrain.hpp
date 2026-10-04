// ffbrain.hpp — N7 step 2: a sparse leaky rate network, pure C++17.
//
// No MNN, no JNI, no Android: this header and its .cpp compile anywhere a
// C++17 compiler does, which is how tests/native/ffbrain_test.cpp on desktop
// and the plugin on device run the SAME arithmetic.
//
// THE CONTRACT IS BIT-EXACT. A GDScript twin must be able to reproduce every
// float, so step() is a fixed order of plain float32 operations: no NEON, no
// FMA, no reassociation. ffbrain.cpp is compiled with -ffp-contract=off for
// exactly that reason (see CMakeLists.txt) — do not "optimise" the loops.
//
// ONE LEASE. gFF() is the single network the plugin owns, the same shape as
// the one-handle-per-thing rule everywhere else in this bridge. Every call
// must arrive on the one worker thread IxMnn.kt serialises on; nothing here
// locks.

#ifndef IX64_FFBRAIN_HPP
#define IX64_FFBRAIN_HPP

#include <cstdint>
#include <string>
#include <vector>

namespace ix64 {
namespace ffbrain {

class FFBrain {
public:
    // Reads <dir>/weights.csr and <dir>/config.json. Returns false and leaves
    // the network untouched-but-released if either is missing or inconsistent;
    // last_error() says which.
    bool load(const std::string& dir);

    // The same network, handed over directly — what tests build.
    // indptr has n+1 entries, indices/data have nnz, the rest have n.
    bool load_from_arrays(int n,
                          const std::vector<int32_t>& indptr,
                          const std::vector<int32_t>& indices,
                          const std::vector<float>& data,
                          const std::vector<float>& tau_ms,
                          const std::vector<float>& bias,
                          const std::vector<uint8_t>& mod_class,
                          float dt_ms);

    // One frame. input may be shorter than n (the tail reads as 0) or null.
    void step(const float* input, int n_in, float dt_ms);

    // Zeroes the membrane potential and the rate vector. What `load` leaves
    // behind, and what `encode` starts from.
    void reset();

    // N10 step 4 — ENCODE. `frames` steps of the SAME `input`, from a reset
    // potential, and the rates after the last of them are what rates() then
    // answers. It is exactly
    //
    //     reset(); for (f = 0; f < frames; ++f) step(input, n_in, dt_ms);
    //
    // and nothing else: the same five lines in the same order, looped, so the
    // GDScript twin (`MnnRuntime.ffbrain_encode` over `FlyConnectomeRef`) can
    // reproduce every float. Do not fold the loop, do not hoist the passes.
    //
    // THE LIVING BRAIN'S STATE IS PUT BACK. There is ONE lease (gFF()), and
    // on a phone the creature is stepping it once a frame while a skill window
    // wants an encode. An encode that reset and walked away would hand the
    // creature a brain that had just been wiped, so `v` (and the rates beside
    // it) are saved before the reset and restored after the last frame. The
    // returned vector is copied out first, so what the caller sees is the
    // encode, and what the creature sees is the frame it was on.
    // `out` receives n floats when it is non-null. frames <= 0 is a no-op
    // that writes nothing and leaves the state alone.
    void encode(const float* input, int n_in, int frames, float dt_ms, float* out);

    const float* rates() const { return rates_.empty() ? nullptr : rates_.data(); }
    const float* potentials() const { return v_.empty() ? nullptr : v_.data(); }
    int n() const { return n_; }
    int nnz() const { return static_cast<int>(data_.size()); }
    float dt_ms() const { return dt_ms_; }
    const std::string& hash() const { return hash_; }
    const std::string& last_error() const { return error_; }
    bool ready() const { return n_ > 0; }

    void release();

private:
    int n_ = 0;
    float dt_ms_ = 16.0f;
    std::string hash_;
    std::string error_;

    std::vector<int32_t> indptr_;
    std::vector<int32_t> indices_;
    std::vector<float> data_;
    std::vector<float> tau_ms_;
    std::vector<float> bias_;
    std::vector<uint8_t> mod_class_;

    std::vector<float> v_;
    std::vector<float> rates_;

    bool validate();
};

// The one lease.
FFBrain& gFF();

}  // namespace ffbrain
}  // namespace ix64

#endif  // IX64_FFBRAIN_HPP
