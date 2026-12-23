# Installs the APK on the CI emulator, starts it and reports whether it stays alive.
apk=$(find .build -path "*outputs/apk/debug/*.apk" | head -1)
adb install -r "$apk" || exit 1
adb logcat -c
adb shell am start -W -n ru.svyazka.app/svyazka.module.MainActivity
sleep 40
pid=$(adb shell pidof ru.svyazka.app | tr -d '\r')

# Small screenshot printed into the log, so it can be read without downloading artifacts.
adb exec-out screencap -p > screen.png
convert screen.png -resize 360x -quality 60 screen.jpg && {
  echo "SCREEN-BEGIN"; base64 -w 200 screen.jpg; echo "SCREEN-END"; }

if [ -z "$pid" ]; then
  echo "APP IS NOT RUNNING"
  adb logcat -d | grep -E "AndroidRuntime|FATAL|Fatal|DEBUG   |UnsatisfiedLink|svyazka|Svyazka|swift" | tail -150
  exit 1
fi
echo "APP IS RUNNING (pid $pid)"
