// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Atharva Patil, P4inz Interactive Labs. Free software: see LICENSE and ADDITIONAL_TERMS.md (the credit must be kept).
#pragma once

class JsonStore;

// Crash-loop protection. After two abnormal ends in a row kinoz starts in safe mode (software decoding, no glass shader,
// taskbar-friendly fullscreen). Safe mode is a rescue, not a new home: the settings the user had are remembered, and they come
// back after three clean runs in a row.
namespace SafeMode {
// Call once per start with whether the last run ended abnormally. Updates the settings; returns true when this start is in safe mode.
bool onStart(JsonStore* settings, bool lastRunCrashed);
}
