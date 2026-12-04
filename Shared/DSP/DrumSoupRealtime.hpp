#pragma once

#include <array>
#include <atomic>
#include <cstddef>
#include <cstdint>
#include <type_traits>
#include <utility>
#include "DrumSoupParameters.h"

namespace drumsoup {

enum class RenderEventType : uint8_t { parameter, noteOn, controlChange, allNotesOff };

struct RenderEvent {
    int32_t sampleOffset = 0;
    RenderEventType type = RenderEventType::parameter;
    DrumSoupParamID parameter = DSParamKickDecay;
    float value = 0;
    int32_t rampFrames = 0;
    uint8_t channel = 0, note = 0, velocity = 0;
};

// One serialized control-side writer and one audio-side reader. Ownership of
// each slot moves through the exchange; neither side accesses the other's slot.
template <class Value>
class LatestSnapshot {
public:
    template <class Input>
    void publish(Input&& value) {
        slots_[writer_] = std::forward<Input>(value);
        writer_ = pending_.exchange(writer_ | kDirty, std::memory_order_acq_rel) & kIndexMask;
    }

    Value* consume() {
        if ((pending_.load(std::memory_order_acquire) & kDirty) == 0) return nullptr;
        reader_ = pending_.exchange(reader_, std::memory_order_acq_rel) & kIndexMask;
        return &slots_[reader_];
    }

private:
    static constexpr int kDirty = 4;
    static constexpr int kIndexMask = 3;
    std::array<Value, 3> slots_{};
    std::atomic<int> pending_{1};
    int writer_ = 2;
    int reader_ = 0;
};

// Bounded multi-producer command queue. The single consumer never waits for a
// producer; a producer interrupted mid-write leaves the command for a later block.
template <class Value, size_t Capacity>
class CommandQueue {
public:
    CommandQueue() {
        for (size_t i = 0; i < Capacity; ++i) cells_[i].sequence.store(i, std::memory_order_relaxed);
    }

    bool push(const Value& value) {
        size_t position = tail_.load(std::memory_order_relaxed);
        for (int attempt = 0; attempt < 8; ++attempt) {
            Cell& cell = cells_[position % Capacity];
            const size_t sequence = cell.sequence.load(std::memory_order_acquire);
            if (sequence == position) {
                if (tail_.compare_exchange_weak(position, position + 1, std::memory_order_relaxed)) {
                    cell.value = value;
                    cell.sequence.store(position + 1, std::memory_order_release);
                    return true;
                }
            } else {
                if (static_cast<std::make_signed_t<size_t>>(sequence - position) < 0) return false;
                position = tail_.load(std::memory_order_relaxed);
            }
        }
        return false;
    }

    bool pop(Value& value) {
        return popIf(value, [](const Value&) { return true; });
    }

    template <class Predicate>
    bool popIf(Value& value, Predicate&& predicate) {
        Cell& cell = cells_[head_ % Capacity];
        if (cell.sequence.load(std::memory_order_acquire) != head_ + 1 || !predicate(cell.value)) return false;
        value = cell.value;
        cell.sequence.store(head_++ + Capacity, std::memory_order_release);
        return true;
    }

private:
    struct Cell {
        std::atomic<size_t> sequence{};
        Value value{};
    };

    std::array<Cell, Capacity> cells_{};
    std::atomic<size_t> tail_{0};
    size_t head_ = 0;
};

} // namespace drumsoup
