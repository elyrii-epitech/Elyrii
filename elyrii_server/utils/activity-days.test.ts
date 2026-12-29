import { expect, test } from "bun:test";
import { calendarDay, consecutiveDayStreak } from "./activity-days";

test("streaks ignore missing timestamps, duplicate activities and future days", () => {
    const today = new Date(2026, 2, 30, 8);
    const yesterday = new Date(2026, 2, 29, 22);
    const previous = new Date(2026, 2, 28);
    expect(consecutiveDayStreak([], today)).toBe(0);
    expect(consecutiveDayStreak([previous], today)).toBe(0);
    expect(consecutiveDayStreak([yesterday, previous], today)).toBe(2);
    expect(consecutiveDayStreak([null, new Date(2026, 3, 1), today, today, previous], today)).toBe(1);
});

test("consecutive calendar dates survive both Paris clock changes", () => {
    const original = process.env.TZ;
    try {
        process.env.TZ = "Europe/Paris";
        for (const [month, day] of [[2, 29], [9, 25]] as const) {
            const start = new Date(2026, month, day);
            const end = new Date(2026, month, day + 1);
            expect(calendarDay(end) - calendarDay(start)).toBe(1);
            expect(consecutiveDayStreak([end, start], end)).toBe(2);
        }
    } finally {
        if (original === undefined) delete process.env.TZ;
        else process.env.TZ = original;
    }
});
