package xray

import "testing"

// TestEmbeddedValidators_SkipWhenDisabled: every embedded validator must honor
// XUI_SKIP_CONFIG_VALIDATION, not just the outbound one — a custom core is the
// authority on what its own protocol settings accept.
func TestEmbeddedValidators_SkipWhenDisabled(t *testing.T) {
	cases := []struct {
		name string
		run  func() error
	}{
		{"tun wfp", func() error { return ValidateTunWfpBlockLeak([]string{"bogus"}) }},
		{"xdrive s3", func() error { return ValidateXDriveS3([]byte(`{"service":"s3"}`)) }},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.run(); err == nil {
				t.Fatal("expected rejection without the flag")
			}
			t.Setenv("XUI_SKIP_CONFIG_VALIDATION", "true")
			if err := tc.run(); err != nil {
				t.Fatalf("flag must skip embedded validation, got: %v", err)
			}
		})
	}
}
