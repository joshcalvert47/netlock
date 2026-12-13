# Netlock in managed mode (Device Owner)

The normal app is the DNS filter. Managed mode adds the parts Android gives only
to a Device Owner (DO):

| Switch | What it does |
|---|---|
| Lock apps | Suspends chosen apps. Their icon stays, but they will not open. |
| Block uninstall | Netlock itself cannot be uninstalled. |
| Always on | Makes Netlock the always-on VPN, so it starts by itself. |
| Lock phone | Locks the screen when you ask. Needs the force-lock policy. |

Only one app can be the Device Owner, and it must be set up on a factory-reset
phone before any account is added.

## Set up

1. Factory-reset the phone.
2. At the first screen, do **not** sign in to any Google account.
3. Enable Developer options: Settings → About phone → tap **Build number** 7 times.
4. Enable **USB debugging** in Developer options.
5. Connect the phone and install the app:

   ```
   adb install -r Android/app/build/outputs/apk/debug/app-debug.apk
   ```

6. Make Netlock the Device Owner:

   ```
   adb shell dpm set-device-owner com.joshc.netlock/.admin.NetlockAdmin
   ```

   You should see `Success: Device owner set to package
   ComponentInfo{com.joshc.netlock/com.joshc.netlock.admin.NetlockAdmin}`.

7. Open Netlock. The **Managed mode** card is now active.

If the command fails with "Not allowed to set the device owner", the phone still
has an account. Remove every account, or factory-reset again and skip sign-in.

## What it cannot do

- It cannot block a browser by name. Use **Lock apps** on the browser instead.
- It cannot stop the owner of the phone from changing Android's VPN settings
  unless always-on VPN is on.
- It cannot hide its own icon. It can block its own uninstall only.

## Leaving managed mode

A Device Owner cannot be removed by a normal app or by `adb shell dpm
remove-active-admin`; that command only works for an admin marked as a test
admin. To leave managed mode, factory-reset the phone.

Remove any suspended apps first, from the **Managed mode** card, so the phone is
usable during the reset.
