// Compare calendar days, not elapsed hours. The server's local day can be
// 23 or 25 hours when daylight saving time changes.
export function calendarDay(date: Date): number {
    return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86_400_000;
}

/** Activity timestamps in descending order. Today may still be in progress. */
export function consecutiveDayStreak(dates: (Date | null)[], now = new Date()): number {
    const today = calendarDay(now);
    let lastDay: number | undefined;
    let streak = 0;
    for (const date of dates) {
        if (!date) continue;
        const day = calendarDay(date);
        if (!Number.isFinite(day) || day > today || day === lastDay) continue;
        if ((lastDay ?? today) - day > 1) break;
        lastDay = day;
        streak++;
    }
    return streak;
}
