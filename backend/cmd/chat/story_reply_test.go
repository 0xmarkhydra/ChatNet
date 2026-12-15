package main

import "testing"

func TestStoryReplyFingerprint(t *testing.T) {
    one, two := int64(29), int64(30)
    legacy := messageRequestFingerprintForwarded(12, "reply", nil, nil, false, 0)
    without := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, nil)
    first := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &one)
    second := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &two)
    if legacy != without || first == legacy || first == second || first != messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &one) {
        t.Fatal("story reference must be immutable and preserve ordinary message fingerprints")
    }
}
