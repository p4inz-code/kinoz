// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Atharva Patil, P4inz Interactive Labs. Free software: see LICENSE and ADDITIONAL_TERMS.md (the credit must be kept).
#pragma once
#include <QCollator>
#include <QLocale>

// The one way kinoz sorts names: "b2" before "b10", upper and lower case alike.
// Qt ignores the number order on the bare "C" locale (a Linux desktop or shell with LANG=C), so English stands in there.
inline QCollator naturalCollator() {
    QCollator c;
    if (c.locale().language() == QLocale::C) c.setLocale(QLocale(QLocale::English, QLocale::UnitedStates));
    c.setNumericMode(true);
    c.setCaseSensitivity(Qt::CaseInsensitive);
    return c;
}
