import DeviceActivity

/// The DeviceActivity monitor used to put the VPN-app shields back every two
/// hours. Netlock no longer detects or blocks VPN apps: iOS allows one VPN at a
/// time, so another VPN stops the filter tunnel instead of slipping past it, and
/// a parent who wants a tailnet pauses filtering on purpose. There is nothing
/// left to repair, and the app no longer registers windows, so this monitor is
/// idle. The target stays in the project so the bundle layout does not change.
final class ActivityMonitor: DeviceActivityMonitor {}
