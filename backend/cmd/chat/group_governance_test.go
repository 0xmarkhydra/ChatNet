package main

import (
	"strings"
	"testing"
)

func TestGroupPermissionMatrix(t *testing.T) {
	denied := groupGovernanceSettings{}
	allowed := groupGovernanceSettings{AdminCanInvite: true, AdminCanApprove: true, AdminCanEditInfo: true}
	for _, action := range []string{"invite", "approve", "edit", "audit"} {
		if !groupPermission("owner", denied, action) {
			t.Errorf("owner must be allowed to %s", action)
		}
		if groupPermission("member", allowed, action) {
			t.Errorf("member must not be allowed to %s", action)
		}
	}
	for _, action := range []string{"invite", "approve", "edit"} {
		if groupPermission("admin", denied, action) {
			t.Errorf("disabled admin permission %s was granted", action)
		}
		if !groupPermission("admin", allowed, action) {
			t.Errorf("enabled admin permission %s was refused", action)
		}
	}
	if !groupPermission("admin", denied, "audit") {
		t.Fatal("admins should read the audit trail")
	}
	if groupPermission("admin", allowed, "unknown") {
		t.Fatal("unknown permissions must default to deny")
	}
}

func TestInviteTokenHash(t *testing.T) {
	token := strings.Repeat("a1", 32)
	hash, ok := inviteHash(token)
	if !ok || len(hash) != 64 || hash == token {
		t.Fatal("invite token must become a separate fixed-length hash")
	}
	hash2, ok := inviteHash(token)
	if !ok || hash != hash2 {
		t.Fatal("same invite token must produce stable hash")
	}
	for _, value := range []string{"", "short", strings.Repeat("z", 64), strings.Repeat("ab", 31), strings.Repeat("0", 65)} {
		if _, valid := inviteHash(value); valid {
			t.Errorf("accepted malformed invitation token: %q", value)
		}
	}
}

func TestDetailedGroupPermissions(t *testing.T) {
	for _, policy := range []string{"everyone", "admins", "owner"} {
		cfg := groupGovernanceSettings{WhoCanSend: policy, WhoCanEditInfo: policy, WhoCanInvite: policy, WhoCanPin: policy, WhoCanCreateChannel: policy, WhoCanMentionAll: policy}
		for _, action := range []string{"send", "edit", "invite", "pin", "channel", "mentionAll"} {
			for _, role := range []string{"owner", "admin", "member", "outsider", ""} {
				want := role == "owner" || (role == "admin" && policy != "owner") || (role == "member" && policy == "everyone")
				if got := groupPermission(role, cfg, action); got != want {
					t.Errorf("%s %s %s: got %v want %v", action, policy, role, got, want)
				}
			}
		}
	}
}
func TestLegacyGroupSettingsPatch(t *testing.T) {
	cfg := groupGovernanceSettings{AdminCanInvite: true, AdminCanEditInfo: true, AdminCanApprove: true, WhoCanSend: "owner", WhoCanEditInfo: "everyone", WhoCanInvite: "everyone", WhoCanPin: "admins", WhoCanCreateChannel: "owner"}
	yes, no := true, false
	updated, ok := applyGroupSettings(cfg, groupSettingsPatch{AdminCanInvite: &yes, AdminCanEditInfo: &yes, RequireApproval: &yes, AdminCanApprove: &no})
	if !ok || updated.WhoCanEditInfo != "everyone" || updated.WhoCanInvite != "everyone" || updated.WhoCanSend != "owner" || updated.WhoCanPin != "admins" || updated.WhoCanCreateChannel != "owner" || !updated.RequireApproval || updated.AdminCanApprove {
		t.Fatalf("legacy round trip lost policy: %+v", updated)
	}
	updated, ok = applyGroupSettings(updated, groupSettingsPatch{AdminCanInvite: &no})
	if !ok || updated.WhoCanInvite != "owner" || updated.AdminCanInvite {
		t.Fatalf("legacy toggle not mapped: %+v", updated)
	}
	everyone, invalid := "everyone", "stranger"
	updated, ok = applyGroupSettings(updated, groupSettingsPatch{WhoCanInvite: &everyone})
	if !ok || !updated.AdminCanInvite {
		t.Fatal("new policy must update legacy projection")
	}
	if _, ok = applyGroupSettings(cfg, groupSettingsPatch{WhoCanSend: &invalid}); ok {
		t.Fatal("invalid policy accepted")
	}
	if _, ok = applyGroupSettings(cfg, groupSettingsPatch{WhoCanInvite: &everyone, AdminCanInvite: &no}); ok {
		t.Fatal("conflicting fields accepted")
	}
}
