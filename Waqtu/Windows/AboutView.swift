import SwiftUI

struct AboutView: View {
    private var versionString: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "moon.stars.fill")
                .font(.system(size: 46))
                .foregroundStyle(.orange)
                .padding(.top, 12)

            Text(L10n.tr("app.name"))
                .font(.system(.title2, design: .rounded).bold())

            Text(L10n.tr("about.version", versionString))
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)

            Text(L10n.tr("about.author"))
                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(.primary)

            Text(L10n.tr("about.privacy"))
                .font(.system(.body, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.tr("about.acknowledgements"))
                    .font(.system(.headline, design: .rounded))

                Text(L10n.tr("about.adhan_credit"))
                    .font(.system(.caption, design: .rounded))

                ScrollView {
                    Text(Self.adhanMITLicense)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 110)
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            }
            .padding(.horizontal, 18)

            Spacer()
        }
        .frame(width: 420, height: 420)
    }

    private static let adhanMITLicense = """
    The MIT License (MIT)
    Copyright (c) 2016 Batoul Apps

    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
    """
}
