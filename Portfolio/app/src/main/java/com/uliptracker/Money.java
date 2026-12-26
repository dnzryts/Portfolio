package com.uliptracker;

import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * Cash-flow tools: the 12-month calendar, idle money, passive income, FD ladders, SIP step-ups,
 * what-if scenarios and the monthly report. Pure calculations; the screens live in MainActivity.
 */
final class Money {
    private Money() { }

    // ------------------------------------------------------------------ data the person enters
    /** A recurring income or expense the app can't see (salary, rent, school fees, household spending …). */
    static class Flow {
        String name = "";
        double amount;
        boolean income;
        int freq = 1;          // months between payments: 1, 3, 6, 12
        int dom = 1;           // day of month
        long start;            // first payment (epoch day); 0 = this month
        long end;              // 0 = no end
        boolean passive;       // income that needs no work (rent, pension, interest payouts)
        String owner = "";

        double monthly() { return amount / Math.max(1, freq); }
    }

    /** Money sent home: amount sent in a foreign currency and the rupees that arrived. */
    static class Remit {
        long day;
        double sent;
        String from = "SGD";
        double got;
        String note = "";

        double rate() { return sent > 0 ? got / sent : 0; }
    }

    // ------------------------------------------------------------------ the calendar
    static final int IN = 0, OUT = 1;

    static class Event {
        final long day;
        final String title, kind;     // kind: Salary, SIP, EMI, Premium, RD, Matures, Income, Expense
        final double amount;          // positive = money in, negative = money out
        Event(long day, String title, String kind, double amount) { this.day = day; this.title = title; this.kind = kind; this.amount = amount; }
    }

    static class Month {
        final LocalDate first;
        final List<Event> events = new ArrayList<>();
        double in, out;
        Month(LocalDate first) { this.first = first; }
        double net() { return in - out; }
        void add(Event e) {
            events.add(e);
            if (e.amount >= 0) in += e.amount; else out += -e.amount;
        }
    }

    private static long dayIn(LocalDate monthFirst, int dom) {
        return monthFirst.withDayOfMonth(Math.min(Math.max(1, dom), monthFirst.lengthOfMonth())).toEpochDay();
    }

    /** Estimated monthly EMI from the outstanding amount, the rate and the end date (standard reducing balance). */
    static double emi(Store.Asset loan, long today) {
        double p = loan.value();
        if (p <= 0 || loan.maturity <= today) return 0;
        int n = (int) Math.max(1, java.time.temporal.ChronoUnit.MONTHS.between(LocalDate.ofEpochDay(today), LocalDate.ofEpochDay(loan.maturity)));
        double r = loan.rate / 1200.0;
        if (r <= 0) return p / n;
        double f = Math.pow(1 + r, n);
        return p * r * f / (f - 1);
    }

    /** Money in and out for the next `months` months (this month first). */
    static List<Month> calendar(Store store, List<Store.Asset> holdings, List<Store.Asset> loans, List<Flow> flows, int months) {
        LocalDate today = LocalDate.now();
        long t0 = today.toEpochDay();
        LocalDate first = today.withDayOfMonth(1);
        List<Month> out = new ArrayList<>();
        for (int i = 0; i < months; i++) out.add(new Month(first.plusMonths(i)));
        long horizonEnd = first.plusMonths(months).toEpochDay() - 1;

        for (int i = 0; i < months; i++) {
            Month m = out.get(i);
            LocalDate mf = m.first;
            // recurring income and spending the person entered
            for (Flow f : flows) {
                long start = f.start > 0 ? f.start : first.toEpochDay();
                long d = dayIn(mf, f.dom);
                if (d < t0 || d < start || (f.end > 0 && d > f.end)) continue;
                long monthsFrom = java.time.temporal.ChronoUnit.MONTHS.between(LocalDate.ofEpochDay(start).withDayOfMonth(1), mf);
                if (monthsFrom % Math.max(1, f.freq) != 0) continue;
                m.add(new Event(d, f.name.isEmpty() ? (f.income ? "Income" : "Expense") : f.name, f.income ? "Income" : "Expense",
                        f.income ? f.amount : -f.amount));
            }
            // SIPs
            for (Store.Asset a : holdings) {
                for (Ledger.Sip s : a.sips) {
                    long d = dayIn(mf, s.dom);
                    if (d < t0 || (s.start > 0 && d < s.start) || (s.end > 0 && d > s.end)) continue;
                    m.add(new Event(d, "SIP · " + a.name, "SIP", -s.amount));
                }
            }
            // recurring deposit instalments
            for (Store.Asset a : holdings) {
                if (!a.isRd() || a.start <= 0 || a.principal <= 0) continue;
                long d = dayIn(mf, LocalDate.ofEpochDay(a.start).getDayOfMonth());
                if (d < t0 || d < a.start || (a.maturity > 0 && d >= a.maturity)) continue;
                m.add(new Event(d, "RD · " + a.name, "RD", -a.principal));
            }
            // loan EMIs (estimated)
            for (Store.Asset l : loans) {
                double e = emi(l, t0);
                if (e <= 0) continue;
                long d = dayIn(mf, l.maturity > 0 ? LocalDate.ofEpochDay(l.maturity).getDayOfMonth() : 5);
                if (d < t0 || d > l.maturity) continue;
                m.add(new Event(d, "EMI · " + l.name, "EMI", -e));
            }
        }
        // deposits that mature in the window
        for (Store.Asset a : holdings) {
            if (!a.isDeposit() || a.maturity < t0 || a.maturity > horizonEnd) continue;
            int i = (int) java.time.temporal.ChronoUnit.MONTHS.between(first, LocalDate.ofEpochDay(a.maturity).withDayOfMonth(1));
            if (i >= 0 && i < months) out.get(i).add(new Event(a.maturity, a.name + " matures", "Matures", a.accruedOn(a.maturity)));
        }
        // insurance premiums
        for (Store.Policy p : store.policies) {
            if (p.nextDue <= 0 || p.premium <= 0) continue;
            LocalDate d = LocalDate.ofEpochDay(p.nextDue);
            int guard = 0;
            while (d.toEpochDay() < t0 && guard++ < 600) d = d.plusMonths(Math.max(1, p.freq));
            while (d.toEpochDay() <= horizonEnd && guard++ < 600) {
                if (p.payUntil > 0 && d.toEpochDay() > p.payUntil) break;
                int i = (int) java.time.temporal.ChronoUnit.MONTHS.between(first, d.withDayOfMonth(1));
                if (i >= 0 && i < months) out.get(i).add(new Event(d.toEpochDay(), "Premium · " + p.name, "Premium", -p.premium));
                d = d.plusMonths(Math.max(1, p.freq));
            }
        }
        for (Month m : out) {
            Collections.sort(m.events, new Comparator<Event>() {
                @Override public int compare(Event a, Event b) { return Long.compare(a.day, b.day); }
            });
        }
        return out;
    }

    // ------------------------------------------------------------------ spending, idle money and passive income
    /** Monthly spending: the figure set in Analytics, otherwise entered expenses + EMIs + premiums. */
    static double monthlySpend(Store store, List<Store.Asset> loans, List<Flow> flows, double manual) {
        if (manual > 0) return manual;
        long today = LocalDate.now().toEpochDay();
        double t = 0;
        for (Flow f : flows) if (!f.income && (f.end == 0 || f.end >= today)) t += f.monthly();
        for (Store.Asset l : loans) t += emi(l, today);
        for (Store.Policy p : store.policies) if (p.nextDue > 0) t += p.yearlyPremium() / 12;
        return t;
    }

    static boolean isCash(Store.Asset a) { return a.type == Store.OTHER && "Savings / cash".equals(a.kind); }

    /** Kinds whose growth is interest you could take out, not just a price going up. */
    static boolean paysInterest(Store.Asset a) {
        if (a.type != Store.OTHER) return false;
        String k = a.kind;
        return "Fixed deposit".equals(k) || "Recurring deposit".equals(k) || "PPF".equals(k) || "EPF".equals(k)
                || "Savings / cash".equals(k) || "Bonds".equals(k);
    }

    static class Passive {
        double dividends, interest, other;      // a year
        double total() { return dividends + interest + other; }
        double monthly() { return total() / 12; }
    }

    /** Income that arrives without work: dividends (last 12 months), interest (next 12 months, estimated), rent etc. */
    static Passive passive(List<Store.Asset> holdings, List<Flow> flows) {
        Passive p = new Passive();
        long today = LocalDate.now().toEpochDay();
        for (Store.Asset a : holdings) {
            for (Ledger.Txn t : a.txns) if (t.kind == Ledger.DIV && t.day > today - 365 && t.day <= today) p.dividends += t.amount;
            if (paysInterest(a)) {
                double now = a.accruedOn(today), later = a.accruedOn(today + 365);
                double gain = later - now;
                if (a.isRd() && a.principal > 0) {        // new instalments aren't income
                    long endPaid = a.maturity > 0 ? Math.min(today + 365, a.maturity - 1) : today + 365;
                    long nowPaid = a.maturity > 0 ? Math.min(today, a.maturity - 1) : today;
                    gain -= a.principal * Math.max(0, a.rdMonths(endPaid) - a.rdMonths(nowPaid));
                }
                if (gain > 0) p.interest += gain;
            }
        }
        for (Flow f : flows) if (f.income && f.passive && (f.end == 0 || f.end >= today)) p.other += f.monthly() * 12;
        return p;
    }

    // ------------------------------------------------------------------ FD ladder
    static class Rung {
        final long start, maturity;
        final double principal, value;
        Rung(long start, long maturity, double principal, double value) { this.start = start; this.maturity = maturity; this.principal = principal; this.value = value; }
    }

    /** Splits `amount` into `rungs` FDs maturing every `gapMonths`, compounding quarterly at `rate`. */
    static List<Rung> ladder(double amount, int rungs, int gapMonths, double rate) {
        List<Rung> out = new ArrayList<>();
        LocalDate today = LocalDate.now();
        double each = Math.floor(amount / rungs / 100) * 100;
        for (int i = 0; i < rungs; i++) {
            double p = i == rungs - 1 ? amount - each * (rungs - 1) : each;
            LocalDate m = today.plusMonths((long) gapMonths * (i + 1));
            double yrs = (m.toEpochDay() - today.toEpochDay()) / 365.0;
            out.add(new Rung(today.toEpochDay(), m.toEpochDay(), p, p * Math.pow(1 + rate / 400.0, 4 * yrs)));
        }
        return out;
    }

    // ------------------------------------------------------------------ SIP step-up
    /** Value after `months` of investing `monthly` at `annualPct` (contributions at the start of each month). */
    static double futureOfMonthly(double monthly, double annualPct, int months) {
        double i = Math.pow(1 + annualPct / 100, 1 / 12.0) - 1;
        if (Math.abs(i) < 1e-9) return monthly * months;
        return monthly * (Math.pow(1 + i, months) - 1) / i * (1 + i);
    }

    static double roundUp100(double v) { return Math.ceil(v / 100) * 100; }

    // ------------------------------------------------------------------ what-if, on real prices
    static class WhatIf {
        double invested, value;
        long from, to;
        final TreeMap<Long, Double> path = new TreeMap<>();     // value over time
        double gain() { return value - invested; }
        double cagr() {
            double yrs = (to - from) / 365.0;
            return invested > 0 && yrs > 0.2 && value > 0 ? (Math.pow(value / invested, 1 / yrs) - 1) * 100 : Double.NaN;
        }
    }

    /** Invest `amount` once, `years` ago, in this instrument's price history. */
    static WhatIf lumpSum(TreeMap<Long, Double> prices, double amount, double years) {
        WhatIf w = new WhatIf();
        if (prices.size() < 2) return w;
        long last = prices.lastKey();
        Map.Entry<Long, Double> start = prices.ceilingEntry(last - Math.round(years * 365));
        if (start == null || start.getValue() <= 0) return w;
        double units = amount / start.getValue();
        w.invested = amount;
        w.from = start.getKey();
        w.to = last;
        for (Map.Entry<Long, Double> e : prices.tailMap(start.getKey(), true).entrySet()) w.path.put(e.getKey(), units * e.getValue());
        w.value = units * prices.lastEntry().getValue();
        return w;
    }

    /** Invest `monthly` on the first trading day of every month for `years`. */
    static WhatIf monthly(TreeMap<Long, Double> prices, double monthly, double years) {
        WhatIf w = new WhatIf();
        if (prices.size() < 2) return w;
        long last = prices.lastKey();
        Map.Entry<Long, Double> start = prices.ceilingEntry(last - Math.round(years * 365));
        if (start == null) return w;
        double units = 0;
        LocalDate next = LocalDate.ofEpochDay(start.getKey());
        w.from = start.getKey();
        w.to = last;
        for (Map.Entry<Long, Double> e : prices.tailMap(start.getKey(), true).entrySet()) {
            if (e.getValue() <= 0) continue;
            if (e.getKey() >= next.toEpochDay()) {
                units += monthly / e.getValue();
                w.invested += monthly;
                next = next.plusMonths(1).withDayOfMonth(1);
            }
            w.path.put(e.getKey(), units * e.getValue());
        }
        w.value = units * prices.lastEntry().getValue();
        return w;
    }

    /** What pausing SIPs for `pauseMonths` costs after `years`, at `annualPct`. */
    static double pauseCost(double monthly, int pauseMonths, int years, double annualPct) {
        int n = years * 12;
        double with = futureOfMonthly(monthly, annualPct, n);
        // the skipped instalments are the first ones: what they would have grown to
        double skipped = futureOfMonthly(monthly, annualPct, pauseMonths) * Math.pow(1 + annualPct / 100, (n - pauseMonths) / 12.0);
        return Math.min(with, skipped);
    }

    // ------------------------------------------------------------------ monthly report
    static class Mover {
        final Store.Asset asset;
        final double pct;
        Mover(Store.Asset asset, double pct) { this.asset = asset; this.pct = pct; }
    }

    static class Report {
        LocalDate month;                 // first day of the month reported on
        double startValue, endValue;
        double dividends, matured;
        final List<Mover> movers = new ArrayList<>();
        double change() { return endValue - startValue; }
        double pct() { return startValue > 0 ? change() / startValue * 100 : Double.NaN; }
    }

    /** The last complete month (or the given month) for these holdings. */
    static Report report(List<Store.Asset> holdings, LocalDate month) {
        Report r = new Report();
        r.month = month.withDayOfMonth(1);
        long s = r.month.toEpochDay() - 1, e = r.month.plusMonths(1).toEpochDay() - 1;
        TreeMap<Long, Double> h = Store.valueHistory(holdings);
        Map.Entry<Long, Double> a = h.floorEntry(s), b = h.floorEntry(e);
        r.startValue = a != null ? a.getValue() : 0;
        r.endValue = b != null ? b.getValue() : 0;
        for (Store.Asset x : holdings) {
            for (Ledger.Txn t : x.txns) if (t.kind == Ledger.DIV && t.day > s && t.day <= e) r.dividends += t.amount;
            if (x.isDeposit() && x.maturity > s && x.maturity <= e) r.matured += x.accruedOn(x.maturity);
            if (x.manual() || x.units <= 0) continue;
            Map.Entry<Long, Double> p0 = x.prices.floorEntry(s), p1 = x.prices.floorEntry(e);
            if (p0 != null && p1 != null && p0.getValue() > 0 && !p0.getKey().equals(p1.getKey()))
                r.movers.add(new Mover(x, (p1.getValue() / p0.getValue() - 1) * 100));
        }
        Collections.sort(r.movers, new Comparator<Mover>() {
            @Override public int compare(Mover m1, Mover m2) { return Double.compare(m2.pct, m1.pct); }
        });
        return r;
    }
}
