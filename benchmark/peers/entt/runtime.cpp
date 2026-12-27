// Native EnTT counterpart of ../../runtime.dart. No game or renderer work.
#include <entt/entt.hpp>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <iomanip>
#include <iostream>
#include <numeric>
#include <stdexcept>
#include <string>
#include <string_view>
#include <vector>

namespace {
constexpr int warmup = 30;
constexpr int samples = 240;
constexpr int stepUs = 8333;
constexpr double dt = stepUs / 1e6;
using Clock = std::chrono::steady_clock;
using Nanoseconds = std::chrono::nanoseconds;

#if defined(__APPLE__)
constexpr auto os = "macos";
#elif defined(__linux__)
constexpr auto os = "linux";
#else
constexpr auto os = "other";
#endif

struct Position {
    int slot;
    double x, y;
};

struct Velocity {
    double x, y;
};

struct Case {
    int count;
    bool churn;
};

template<bool grouped>
void run(Case workload, bool reverse) {
    const auto [count, churn] = workload;
    const int batch = churn ? count / 100 : 0;

    entt::registry registry;
    registry.storage<entt::entity>().reserve(count + 1);
    registry.storage<Position>().reserve(count + 1);
    registry.storage<Velocity>().reserve(count + 1);
    const auto spawn = [&](int slot, int birth) {
        const auto id = registry.create();
        registry.emplace<Position>(id, slot, double(birth), -double(birth));
        registry.emplace<Velocity>(id, double(slot % 53 + 1), double(slot % 31 - 16));
        return id;
    };

    const auto marker = registry.create();
    registry.emplace<Position>(marker, -1, 0., 0.);
    std::vector<entt::entity> ids(count);
    for (int slot = 0; slot < count; ++slot) {
        ids[slot] = spawn(slot, 0);
    }

    // Establish the join once, after population, to match a cached query.
    // In group mode EnTT keeps both columns packed during all timed edits.
    auto movers = [&] {
        if constexpr (grouped) {
            return registry.group<Position, Velocity>();
        } else {
            return registry.view<Position, Velocity>();
        }
    }();

    int frames = 0;
    std::int64_t visits = 0;
    const auto advance = [&](int tick) {
        const int first = tick % 100 * batch;
        for (int i = first; i < first + batch; ++i) {
            registry.destroy(ids[i]);
        }
        for (int i = first; i < first + batch; ++i) {
            ids[i] = spawn(i, tick + 1);
        }
        movers.each([&](Position &p, const Velocity &v) {
            p.x += v.x * dt;
            p.y += v.y * dt;
            ++visits;
        });
        ++frames;
    };

    // Verify by slot and component lookup independently of iteration order.
    // Explicit exceptions keep every check active in the -DNDEBUG executable.
    const auto verify = [&](int ticks) {
        if (visits != std::int64_t(count) * ticks || frames != ticks ||
            registry.view<entt::entity>().size() != ids.size() + 1 ||
            !registry.valid(marker) || !registry.all_of<Position>(marker) ||
            registry.any_of<Velocity>(marker) || registry.get<Position>(marker).slot != -1) {
            throw std::runtime_error("Wrong visits, population or marker at tick " + std::to_string(ticks));
        }
        std::vector<bool> seen(count);
        std::int64_t checksum = 0;
        for (const auto id : movers) {
            const Position &p = registry.get<Position>(id);
            const int slot = p.slot;
            if (slot < 0 || slot >= count || seen[slot] || id != ids[slot]) {
                throw std::runtime_error("Unexpected or duplicate mover at tick " + std::to_string(ticks));
            }
            // Positive modulo, including slots untouched during warmup.
            const int age = batch == 0 ? ticks : (ticks - 1 - slot / batch + 100) % 100 + 1;
            const int birth = batch == 0 || age > ticks ? 0 : ticks - age + 1;
            const double seconds = (birth == 0 ? ticks : age) * stepUs / 1e6;
            const double x = birth + (slot % 53 + 1) * seconds;
            const double y = -birth + (slot % 31 - 16) * seconds;
            if (!std::isfinite(p.x) || !std::isfinite(p.y) ||
                std::abs(p.x - x) > 1e-8 || std::abs(p.y - y) > 1e-8) {
                throw std::runtime_error("Wrong position at slot " + std::to_string(slot));
            }
            seen[slot] = true;
            checksum += std::llround((p.x - p.y) * 1e6);
        }
        if (std::find(seen.begin(), seen.end(), false) != seen.end()) {
            throw std::runtime_error("Missing mover at tick " + std::to_string(ticks));
        }
        return checksum;
    };

    for (int i = 0; i < warmup; ++i) {
        advance(i);
    }
    verify(warmup);
    std::array<std::int64_t, samples> ns{};
    for (int i = 0; i < samples; ++i) {
        const auto start = Clock::now();
        advance(warmup + i);
        ns[i] = std::chrono::duration_cast<Nanoseconds>(Clock::now() - start).count();
    }
    const auto checksum = verify(warmup + samples);
    std::sort(ns.begin(), ns.end());
    const auto percentile = [&](int p) { return ns[(samples * p + 99) / 100 - 1] / 1e6; };
    const auto over = std::count_if(ns.begin(), ns.end(), [](auto t) { return t * 120 > 1000000000; });
    const double mean = std::accumulate(ns.begin(), ns.end(), 0.0) / samples / 1e6;
    std::cout << std::setprecision(15) << std::boolalpha
              << R"({"entt":")" << ENTT_VERSION << R"(","compiler":"clang )" << __clang_version__
              << R"(","os":")" << os << R"(","reverse":)" << reverse
              << R"(,"mode":")" << (churn ? "churn" : "movement")
              << R"(","method":")" << (grouped ? "enttGroup" : "enttView")
              << R"(","movers":)" << count << R"(,"replacedPerStep":)" << batch
              << R"(,"stepUs":)" << stepUs << R"(,"warmup":)" << warmup
              << R"(,"samples":)" << samples << R"(,"visits":)" << visits
              << R"(,"checksum":)" << checksum << R"(,"meanMs":)" << mean
              << R"(,"p50Ms":)" << percentile(50) << R"(,"p95Ms":)" << percentile(95)
              << R"(,"p99Ms":)" << percentile(99) << R"(,"maxMs":)" << ns.back() / 1e6
              << R"(,"over120Hz":)" << over << "}\n";
}
} // namespace

int main(int argc, char **argv) {
    bool group = false, reverse = false;
    for (int i = 1; i < argc; ++i) {
        const std::string_view arg(argv[i]);
        if (!group && arg == "--group") {
            group = true;
        } else if (!reverse && arg == "--reverse") {
            reverse = true;
        } else {
            std::cerr << "Usage: runtime [--group] [--reverse]\n";
            return 2;
        }
    }
    std::array cases{Case{10000, false}, Case{10000, true}, Case{100000, false}, Case{100000, true}};
    if (reverse) {
        std::reverse(cases.begin(), cases.end());
    }
    try {
        for (const auto workload : cases) {
            if (group) {
                run<true>(workload, reverse);
            } else {
                run<false>(workload, reverse);
            }
        }
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
