#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p work/checks work/tun
swiftc -module-cache-path work/checks/ModuleCache -parse-as-library \
 Sources/V2RayPersonal/CoreEngine.swift Sources/V2RayPersonal/AppModel.swift \
 Sources/V2RayPersonal/ConfigParser.swift Sources/V2RayPersonal/LocationResolver.swift \
 Sources/V2RayPersonal/SubscriptionClient.swift Sources/V2RayPersonal/SystemProxy.swift \
 Sources/V2RayPersonal/Security.swift Sources/V2RayPersonal/LatencyProbe.swift \
 Sources/V2RayPersonal/EnergyPolicy.swift Sources/V2RayPersonal/GlobalTunnel.swift \
 Tests/Checks.swift -o work/checks/checks
work/checks/checks
for file in work/checks/config-*.json work/tun/user-runtime.json; do
 Vendor/Xray/xray run -test -config "$file"
done
