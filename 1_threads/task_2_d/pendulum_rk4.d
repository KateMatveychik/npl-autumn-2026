import std.stdio : writefln;
import std.math : sin, cos, abs;
import std.parallelism : parallel, totalCPUs;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.range : iota;

enum double gOverL = 9.81;  // g / L при g = 9.81 м/с^2, L = 1 м
enum double dt = 0.01;
enum size_t steps = 2500;   // T = 25 с
enum size_t nTheta = 80;    // сетка начальных углов [-2.8, 2.8] рад
enum size_t nOmega = 50;    // сетка угловых скоростей [-8.0, 8.0] рад/с
enum size_t chunkSize = 64; // размер блока задач для одного потока
enum int runs = 5;

struct State {
    double theta, omega;
}

struct Result {
    double theta, omega, maxAbsOmega, energyDrift;
    bool rotates;
}

State deriv(State s) {
    return State(s.omega, -gOverL * sin(s.theta));
}

double energy(State s) {
    return 0.5 * s.omega * s.omega + gOverL * (1.0 - cos(s.theta));
}

// Один шаг классического метода Рунге–Кутты 4-го порядка (RK4)
State rk4Step(State s, double h) {
    auto k1 = deriv(s);
    auto k2 = deriv(State(s.theta + 0.5 * h * k1.theta, s.omega + 0.5 * h * k1.omega));
    auto k3 = deriv(State(s.theta + 0.5 * h * k2.theta, s.omega + 0.5 * h * k2.omega));
    auto k4 = deriv(State(s.theta + h * k3.theta, s.omega + h * k3.omega));

    return State(
        s.theta + (h / 6.0) * (k1.theta + 2.0 * k2.theta + 2.0 * k3.theta + k4.theta),
        s.omega + (h / 6.0) * (k1.omega + 2.0 * k2.omega + 2.0 * k3.omega + k4.omega)
    );
}

Result integrate(State s0) {
    auto s = s0;
    double e0 = energy(s0);
    double maxOmega = abs(s0.omega);

    foreach (_; 0 .. steps) {
        s = rk4Step(s, dt);
        double w = abs(s.omega);
        if (w > maxOmega) maxOmega = w;
    }

    return Result(s.theta, s.omega, maxOmega, abs(energy(s) - e0), e0 > 2.0 * gOverL);
}

void runSequential(const State[] inits, Result[] outRes) {
    foreach (i; 0 .. inits.length)
        outRes[i] = integrate(inits[i]);
}

// Каждый поток пишет только в свой индекс i — гонок данных нет
void runParallel(const State[] inits, Result[] outRes) {
    foreach (i; parallel(iota(inits.length), chunkSize))
        outRes[i] = integrate(inits[i]);
}

double bench(void function(const State[], Result[]) fn, const State[] inits, Result[] outRes) {
    fn(inits, outRes); // прогревочный прогон
    double totalMs = 0.0;

    foreach (_; 0 .. runs) {
        auto sw = StopWatch(AutoStart.yes);
        fn(inits, outRes);
        sw.stop();
        totalMs += sw.peek.total!"usecs" / 1000.0;
    }
    return totalMs / runs;
}

void main() {
    auto inits = new State[](nTheta * nOmega);
    size_t idx = 0;
    foreach (i; 0 .. nTheta) {
        double th0 = -2.8 + 5.6 * i / (nTheta - 1);
        foreach (j; 0 .. nOmega) {
            double om0 = -8.0 + 16.0 * j / (nOmega - 1);
            inits[idx++] = State(th0, om0);
        }
    }

    auto res1 = new Result[](inits.length);
    auto resN = new Result[](inits.length);

    double t1 = bench(&runSequential, inits, res1);
    double tN = bench(&runParallel, inits, resN);

    bool match = true;
    size_t rotations = 0;
    double sumAbsTheta = 0.0, maxAbsTheta = 0.0, maxAbsOmega = 0.0;
    double sumDrift = 0.0, maxDrift = 0.0;

    foreach (i; 0 .. inits.length) {
        if (abs(res1[i].theta - resN[i].theta) > 1e-12 ||
            abs(res1[i].omega - resN[i].omega) > 1e-12)
            match = false;

        auto r = resN[i];
        if (r.rotates) rotations++;
        double ath = abs(r.theta);
        sumAbsTheta += ath;
        if (ath > maxAbsTheta) maxAbsTheta = ath;
        if (r.maxAbsOmega > maxAbsOmega) maxAbsOmega = r.maxAbsOmega;
        sumDrift += r.energyDrift;
        if (r.energyDrift > maxDrift) maxDrift = r.energyDrift;
    }

    writefln("Траекторий: %d (%dx%d) | шагов на траекторию: %d | T = %.1f с",
        inits.length, nTheta, nOmega, steps, steps * dt);
    writefln("Колебаний: %d | вращений (E0 > 2g/L): %d", inits.length - rotations, rotations);
    writefln("Средний |theta(T)|: %.4f рад | макс |theta(T)|: %.4f рад | макс |omega|: %.4f рад/с",
        sumAbsTheta / inits.length, maxAbsTheta, maxAbsOmega);
    writefln("Погрешность сохранения энергии |E(T)-E0|: средний = %.2e, макс = %.2e",
        sumDrift / inits.length, maxDrift);
    writefln("\nПотоков: %d | совпадение результатов: %s", totalCPUs, match);
    writefln("Время (1 поток):   %.2f мс", t1);
    writefln("Время (%d потоков): %.2f мс", totalCPUs, tN);
    writefln("Ускорение: %.2fx", t1 / tN);
}
