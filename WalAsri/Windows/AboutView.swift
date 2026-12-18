import SwiftUI

struct AboutView: View {
    private var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(WaqtuStyle.accent)
                .frame(width: 68, height: 68)
                .background(WaqtuStyle.accent.opacity(0.18), in: Circle())
                .padding(.top, 14)

            Text(L10n.tr("app.full_name"))
                .font(.system(.title3, design: .rounded).bold())
                .foregroundStyle(WaqtuStyle.primaryText)
                .multilineTextAlignment(.center)

            Text(L10n.tr("about.version", versionString))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(WaqtuStyle.secondaryText)

            Text(L10n.tr("about.author"))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(WaqtuStyle.primaryText)

            Text(L10n.tr("about.privacy"))
                .font(.system(.body, design: .rounded))
                .foregroundStyle(WaqtuStyle.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            Divider()
                .overlay(WaqtuStyle.borderStroke)

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("about.acknowledgements"))
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(WaqtuStyle.primaryText)

                Text(L10n.tr("about.adhan_credit"))
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(WaqtuStyle.secondaryText)

                ScrollView {
                    Text(Self.adhanMITLicense)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(WaqtuStyle.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 110)
                .padding(8)
                .background(WaqtuStyle.cardFill.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(WaqtuStyle.borderStroke, lineWidth: 1))
            }
            .padding(.horizontal, 18)

            Spacer()
        }
        .frame(width: 420, height: 440)
        .background(WaqtuStyle.canvasGradient.ignoresSafeArea())
        .tint(WaqtuStyle.accent)
        .preferredColorScheme(.dark)
    }

    private static let adhanMITLicense = """
    The MIT License (MIT)
    Copyright (c) 2016 Batoul Apps

    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
    """
}
