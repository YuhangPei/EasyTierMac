import ProjectDescription

let project = Project(
    name: "EasyTierMac",
    organizationName: "EasyTier",
    options: .options(
        automaticSchemesOptions: .enabled()
    ),
    targets: [
        .target(
            name: "EasyTierMac",
            destinations: .macOS,
            product: .app,
            bundleId: "cn.easytier.EasyTierMac",
            deploymentTargets: .macOS("14.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleDisplayName": "EasyTier",
                "LSApplicationCategoryType": "public.app-category.utilities",
                "LSUIElement": false,
            ]),
            sources: ["Sources/EasyTierMac/**"],
            resources: ["Resources/Branding/**"],
            settings: .settings(base: [
                "SWIFT_VERSION": "6.0",
                "MACOSX_DEPLOYMENT_TARGET": "14.0",
            ])
        ),
        .target(
            name: "EasyTierPrivilegedHelper",
            destinations: .macOS,
            product: .commandLineTool,
            bundleId: "cn.easytier.EasyTierMac.Helper",
            deploymentTargets: .macOS("14.0"),
            sources: ["Sources/EasyTierPrivilegedHelper/**"],
            resources: [],
            settings: .settings(base: [
                "SWIFT_VERSION": "6.0",
                "MACOSX_DEPLOYMENT_TARGET": "14.0",
            ])
        ),
    ]
)
