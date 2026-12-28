// Native counterpart of ../../queries.dart. Each case owns a fresh registry.
#include <entt/entt.hpp>

#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <tuple>
#include <type_traits>
#include <vector>

namespace {
#if defined(__APPLE__)
constexpr auto os = "macos";
#elif defined(__linux__)
constexpr auto os = "linux";
#else
constexpr auto os = "other";
#endif
constexpr int warmup = 30, samples = 240;
using Clock = std::chrono::steady_clock;
using Value = std::int64_t;
struct Hull { Value value; };
struct Hit { Value value; };
struct Armour { Value value; };
struct Boost { Value value; };
struct Shield { Value value; };
struct Disabled {};

enum Mode { dense, sparse, excluded, edits };
constexpr std::array names{"dense", "sparse", "excluded", "edits"};

template<bool grouped, bool filter, class... Extra>
void run(Mode mode, int count, bool reverse) {
    constexpr int width = 3 + sizeof...(Extra);
    const int batch = count / 100;
    entt::registry registry;
    std::vector<entt::entity> ids(count);
    registry.create(ids.begin(), ids.end());
    for (int i = 0; i < count; ++i) {
        const auto id = ids[i];
        registry.emplace<Hull>(id, 50000 + i);
        registry.emplace<Hit>(id, 20 + i % 17);
        if (mode != sparse || i % 10 == 0) registry.emplace<Armour>(id, i % 11);
        if constexpr (width >= 4) registry.emplace<Boost>(id, i % 7);
        if constexpr (width == 5) registry.emplace<Shield>(id, i % 3);
        if (filter && i % 2) registry.emplace<Disabled>(id);
    }

    auto targets = [&] {
        using Skip = std::conditional_t<filter, entt::exclude_t<Disabled>, entt::exclude_t<>>;
        if constexpr (grouped) return registry.group<Hull, Hit, Armour, Extra...>(entt::get<>, Skip{});
        else return registry.view<Hull, Hit, Armour, Extra...>(Skip{});
    }();
    Value visits = 0;
    const auto step = [&](int tick) {
        if (mode == edits) {
            const int first = tick % 100 * batch;
            for (int i = first; i < first + batch; ++i) {
                if (registry.all_of<Disabled>(ids[i])) registry.remove<Disabled>(ids[i]);
                else registry.emplace<Disabled>(ids[i]);
            }
        }
        targets.each([&](Hull &h, const Hit &hit, const Armour &armour, const Extra &...extra) {
            Value damage = hit.value - armour.value;
            if constexpr (width >= 4) damage += std::get<0>(std::tie(extra...)).value;
            if constexpr (width == 5) damage -= std::get<1>(std::tie(extra...)).value;
            h.value -= damage;
            ++visits;
        });
    };
    // Reconstruct eligibility by spawn slot, independently of EnTT's ordering.
    const auto verify = [&](int ticks) {
        Value expected = 0, checksum = 0;
        for (int i = 0; i < count; ++i) {
            bool disabled = filter && i % 2;
            int active = disabled || (mode == sparse && i % 10 != 0) ? 0 : ticks;
            if (mode == edits) {
                for (int t = i / batch; t < ticks; t += 100) {
                    disabled = !disabled;
                    active += disabled ? t - ticks : ticks - t;
                }
            }
            const Value damage = 20 + i % 17 - i % 11 + (width >= 4 ? i % 7 : 0)
                - (width == 5 ? i % 3 : 0);
            const auto hull = registry.get<Hull>(ids[i]).value;
            if (hull != 50000 + i - damage * active ||
                disabled != registry.all_of<Disabled>(ids[i])) {
                throw std::runtime_error("Wrong hull or membership at " + std::to_string(i));
            }
            expected += active;
            checksum += hull * (i + 1);
        }
        if (visits != expected) throw std::runtime_error("Wrong visit count");
        return checksum;
    };
    for (int t = 0; t < warmup; ++t) step(t);
    verify(warmup);
    std::array<Value, samples> ns;
    for (int t = 0; t < samples; ++t) {
        const auto start = Clock::now();
        step(t + warmup);
        ns[t] = std::chrono::duration_cast<std::chrono::nanoseconds>(Clock::now() - start).count();
    }
    const auto checksum = verify(warmup + samples);
    std::sort(ns.begin(), ns.end());
    const auto ms = [&](int p) { return ns[(samples * p + 99) / 100 - 1] / 1e6; };
    std::cout << std::setprecision(15) << std::boolalpha
              << R"({"entt":")" << ENTT_VERSION << R"(","compiler":")" << __VERSION__
              << R"(","os":")" << os << R"(","method":")" << (grouped ? "enttGroup" : "enttView")
              << R"(","mode":")" << names[mode] << R"(","components":)" << width
              << R"(,"entities":)" << count << R"(,"reverse":)" << reverse
              << R"(,"warmup":)" << warmup << R"(,"samples":)" << samples
              << R"(,"visits":)" << visits << R"(,"checksum":)" << checksum
              << R"(,"p50Ms":)" << ms(50) << R"(,"p95Ms":)" << ms(95)
              << R"(,"p99Ms":)" << ms(99) << R"(,"maxMs":)" << ms(100) << "}\n";
}

template<bool grouped, bool filter>
void dispatch(int width, Mode mode, int count, bool reverse) {
    switch (width) {
        case 3: run<grouped, filter>(mode, count, reverse); break;
        case 4: run<grouped, filter, Boost>(mode, count, reverse); break;
        case 5: run<grouped, filter, Boost, Shield>(mode, count, reverse); break;
    }
}
} // namespace

int main(int argc, char **argv) {
    const std::string_view method = argc >= 2 ? argv[1] : "";
    const std::string_view option = argc >= 3 ? argv[2] : "";
    const bool reverse = option == "--reverse";
    const bool smoke = option == "--smoke";
    if (argc > 3 || (method != "view" && method != "group") || (argc == 3 && !reverse && !smoke)) {
        std::cerr << "Usage: queries view|group [--smoke|--reverse]\n";
        return 2;
    }
    const int count = smoke ? 100 : 100000;
    for (int n = 0; n < 12; ++n) {
        const int index = reverse ? 11 - n : n;
        const int width = 3 + index / 4;
        const auto mode = static_cast<Mode>(index % 4);
        const bool filter = mode == excluded || mode == edits;
        if (method == "view") {
            if (filter) dispatch<false, true>(width, mode, count, reverse);
            else dispatch<false, false>(width, mode, count, reverse);
        } else {
            if (filter) dispatch<true, true>(width, mode, count, reverse);
            else dispatch<true, false>(width, mode, count, reverse);
        }
    }
}
