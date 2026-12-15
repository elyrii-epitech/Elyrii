import {expect, test} from "bun:test";
import {initialProgress} from "./quest.contracts";

const conditions = [
    {type: "mood_count", target: 4, period: "week"},
    {type: "journal_count", target: 2, period: "all_time"},
    {type: "mood_streak", target: 3},
];

test("accepted proposals keep their rolling windows; other conditions count from acceptance", () => {
    const progress = initialProgress(conditions, true);
    expect(progress.condition_0!.startedAt).toBeUndefined();
    expect(progress.condition_1!.startedAt).toBeString();
    expect(progress.condition_2!.startedAt).toBeString();
});

test("started challenges count every condition from now", () => {
    const progress = initialProgress(conditions);
    expect(Object.values(progress).every(condition => typeof condition.startedAt === "string")).toBe(true);
});
