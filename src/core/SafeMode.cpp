// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Atharva Patil, P4inz Interactive Labs. Free software: see LICENSE and ADDITIONAL_TERMS.md (the credit must be kept).
#include "core/SafeMode.h"
#include "core/JsonStore.h"
#include "core/Log.h"
#include <QJsonObject>

namespace SafeMode {
bool onStart(JsonStore* s, bool crashed) {
    const int streak = crashed ? int(s->num("crashStreak", 0)) + 1 : 0;
    s->set("crashStreak", streak);
    if (streak >= 2) {
        if (!s->flag("safeActive", false)) {                         // remember what the user had, so it can be put back
            QJsonObject prev; prev["decode"] = s->get("decode", 0); prev["glass"] = s->get("glass", true); prev["fsSafe"] = s->get("fsSafe", false);
            s->set("safePrev", prev); s->set("safeActive", true);
        }
        s->set("safeClean", 0);
        s->set("decode", 2); s->set("glass", false); s->set("fsSafe", true);
        Log::warn("safe", QStringLiteral("entering safe mode after %1 abnormal ends in a row").arg(streak));
        return true;
    }
    if (s->flag("safeActive", false) && !crashed) {
        const int clean = int(s->num("safeClean", 0)) + 1;
        if (clean >= 3) {
            const QJsonObject prev = s->get("safePrev").toObject();
            s->set("decode", prev.value("decode").toInt(0)); s->set("glass", prev.value("glass").toBool(true)); s->set("fsSafe", prev.value("fsSafe").toBool(false));
            s->remove("safePrev"); s->remove("safeActive"); s->remove("safeClean");
            Log::info("safe", QStringLiteral("three clean runs: normal decoding, glass and fullscreen settings restored"));
        } else s->set("safeClean", clean);
    }
    return false;
}
}
