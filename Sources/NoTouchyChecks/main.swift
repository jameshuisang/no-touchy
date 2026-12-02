import Foundation
import NoTouchyCore

// Behaviour checks for the guard logic. Run with: swift run NoTouchyChecks

var failures = 0

func expect(_ got: GuardAction, _ want: GuardAction, _ label: String) {
    if got == want {
        print("  ok    \(label)")
    } else {
        failures += 1
        print("  FAIL  \(label): got \(got), want \(want)")
    }
}

func keys(_ machine: inout GuardStateMachine, _ text: String, from start: TimeInterval) -> [GuardAction] {
    text.enumerated().map { index, character in
        machine.handle(.key(String(character)), at: start + Double(index) * 0.1)
    }
}

print("stranger at the keyboard")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    expect(m.handle(.key("x"), at: 0.5), .ignore, "input during arm grace is ignored")
    expect(m.handle(.key("x"), at: 2.0), .showWarning, "first touch shows the warning")
    expect(m.handle(.key("y"), at: 2.2), .ignore, "touch while the warning is still landing is ignored")
    expect(m.handle(.key("z"), at: 4.0), .playAlarm, "touching again plays the alarm")
    expect(m.handle(.key("z"), at: 5.0), .ignore, "alarm is not restarted while playing")
    expect(m.handle(.key("z"), at: 15.0), .showWarning, "after the alarm the cycle starts over with a warning")
    expect(m.handle(.key("z"), at: 15.5), .ignore, "touch while the second warning is landing is ignored")
    expect(m.handle(.key("z"), at: 18.0), .playAlarm, "touching again plays the alarm a second time")
    expect(m.handle(.key("z"), at: 60.0), .showWarning, "and the cycle starts over once more")
    expect(m.handle(.key("z"), at: 63.0), .playAlarm, "third time round still ends in the alarm")
}

print("alarm cut short")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    _ = m.handle(.other, at: 2.0)
    expect(m.handle(.other, at: 4.0), .playAlarm, "alarm starts")
    m.alarmEnded()
    expect(m.handle(.other, at: 5.0), .showWarning, "a touch after the alarm stops early is warned first")
    expect(m.handle(.other, at: 7.0), .playAlarm, "then the alarm plays again")
}

print("clicks, scrolls and keys without characters")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    expect(m.handle(.other, at: 2.0), .showWarning, "click shows the warning")
    expect(m.handle(.key(nil), at: 5.0), .playAlarm, "characterless key after a warning plays the alarm")
}

print("owner unlocking")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    expect(m.handle(.key("o"), at: 2.0), .ignore, "code prefix is silent (o)")
    expect(m.handle(.key("p"), at: 2.1), .ignore, "code prefix is silent (p)")
    expect(m.handle(.key("e"), at: 2.2), .ignore, "code prefix is silent (e)")
    expect(m.handle(.key("n"), at: 2.3), .ignore, "code prefix is silent (n)")
    expect(m.handle(.key("7"), at: 2.4), .disarm, "full code disarms")
}

print("typo, then retry")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    _ = keys(&m, "op", from: 2.0)
    expect(m.handle(.key("x"), at: 2.2), .showWarning, "typo counts as a touch")
    let retry = keys(&m, "open7", from: 2.3)
    expect(retry.last ?? .ignore, .disarm, "retyping the code inside the warning grace disarms")
    if retry.dropLast().contains(where: { $0 != .ignore }) {
        failures += 1
        print("  FAIL  retyping the code should be silent until it completes: \(retry)")
    } else {
        print("  ok    retyping the code is silent until it completes")
    }
}

print("code with a repeated prefix")
do {
    var m = GuardStateMachine(code: "aab", armedAt: 0)
    let actions = keys(&m, "aaab", from: 2.0)
    expect(actions.last ?? .ignore, .disarm, "aaab unlocks code aab")
    expect(actions.first ?? .disarm, .ignore, "leading a is silent")
}

print("unlocking mid-alarm")
do {
    var m = GuardStateMachine(code: "open7", armedAt: 0)
    _ = m.handle(.other, at: 2.0)
    expect(m.handle(.other, at: 4.0), .playAlarm, "alarm starts")
    expect(keys(&m, "open7", from: 5.0).last ?? .ignore, .disarm, "code typed during the alarm disarms")
}

print("unlock shortcut")
do {
    var m = GuardStateMachine(code: "", armedAt: 0)
    expect(m.handle(.key("x"), at: 2.0), .showWarning, "any other key is still a touch")
    expect(m.handle(.unlockShortcut, at: 2.1), .disarm, "shortcut disarms while the warning is up")
    var n = GuardStateMachine(code: "", armedAt: 0)
    _ = n.handle(.other, at: 2.0)
    _ = n.handle(.other, at: 4.0)
    expect(n.handle(.unlockShortcut, at: 5.0), .disarm, "shortcut disarms mid-alarm")
}

if failures > 0 {
    print("\n\(failures) check(s) failed")
    exit(1)
}
print("\nall checks passed")
