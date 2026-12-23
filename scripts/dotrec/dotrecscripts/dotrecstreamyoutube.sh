#!/usr/bin/env bash
set -o pipefail
clear
printf '%s\n' 'dotREC | YouTube Live' '=====================' 'Connected monitors:'
xrandr | grep ' connected' || true
printf 'DISPLAY: %s\n\n' "$DISPLAY"
sourcefile="$HOME/.sourcesdotrec.txt"
if [[ ! -r "$sourcefile" ]]; then echo "Missing $sourcefile"; exit 1; fi
get_source() { sed -n "s/^$1=//p" "$sourcefile" | head -n 1 | tr -d '"'; }
audiosistema=$(get_source audiosource)
audiomic=$(get_source micsource)
display=$(get_source display)
[[ -n "$display" ]] || display="$DISPLAY"
[[ -n "$audiosistema" && -n "$audiomic" && -n "$display" ]] || { echo 'Missing audio or display source.'; exit 1; }
# Accept :0, :0.0, or the display format already stored in dotREC.
display=${display%%+*}
[[ "$display" =~ ^:[0-9]+(\.[0-9]+)?$ ]] || { echo 'Invalid X11 display.'; exit 1; }
[[ "$display" == *.* ]] || display="$display.0"
ask_pattern() {
 local label="$1" regex="$2" variable="$3" value
 while :; do
  read -r -p "$label" value || exit 1
  if [[ "$value" =~ $regex ]]; then printf -v "$variable" '%s' "$value"; return; fi
  echo 'Invalid value. Please try again.'
 done
}
ask_choice() {
 local label="$1" variable="$2" value
 while :; do
  read -r -p "$label" value || exit 1
  case "$value" in y|Y|n|N) printf -v "$variable" '%s' "${value,,}"; return;; esac
  echo 'Enter y or n.'
 done
}
echo '--- SCREEN CAPTURE ---'
ask_pattern 'Capture resolution (WIDTHxHEIGHT, e.g. 1366x768): ' '^[0-9]+x[0-9]+$' videoSize
ask_pattern 'Capture FPS (1-60): ' '^[0-9]+$' fps
(( 10#$fps >= 1 && 10#$fps <= 60 )) || { echo 'FPS must be 1-60.'; exit 1; }
fps=$((10#$fps))
ask_pattern "Monitor coordinates (X,Y, e.g. 0,0) for ${display}+: " '^[0-9]+,[0-9]+$' coordenadas

echo; echo '--- AUDIO ---'
ask_pattern 'Microphone volume in dB (e.g. 5, -10, 0): ' '^-?[0-9]+([.][0-9]+)?$' volmic
ask_pattern 'System audio volume in dB (e.g. 5, -10, 0): ' '^-?[0-9]+([.][0-9]+)?$' volsystem
ask_pattern 'System audio delay in milliseconds (e.g. 150, 0): ' '^[0-9]+$' delayms
ask_choice 'Include microphone? (y/n): ' usemic

echo; echo '--- VIDEO PROCESSING ---'
ask_choice 'Resize output video? (y/n): ' resize
filters=()
if [[ "$resize" == y ]]; then
 ask_pattern 'Output resolution (WIDTHxHEIGHT, e.g. 1280x720): ' '^[0-9]+x[0-9]+$' outputSize
 filters+=("scale=${outputSize/x/:}:flags=bicubic")
fi
filters+=("format=yuv420p")
video_filter=$(IFS=,; echo "${filters[*]}")
cat <<'PRESETS'

--- H.264 ENCODING PRESET ---
A faster preset uses less CPU but compresses less efficiently.
At the same bitrate, a slower preset can improve image quality.
  ultrafast - Lowest CPU load; lower quality at the same bitrate.
  superfast - Very low CPU load; slightly better compression.
  veryfast  - Good starting point for modest computers.
  faster    - More CPU usage; improved compression.
  fast      - Higher CPU usage; better compression.
  medium    - Balanced compression; x264 standard preset.
  slow      - Heavy CPU usage; improved compression.
  slower    - Very heavy CPU usage; small additional gains.
  veryslow  - Extremely CPU-intensive; not ideal for live gaming.
  placebo   - Impractically slow; not recommended.
PRESETS
while :; do
 read -r -p 'Encoding preset: ' preset || exit 1
 case "$preset" in ultrafast|superfast|veryfast|faster|fast|medium|slow|slower|veryslow|placebo) break;; esac
 echo 'Choose a preset from the list.'
done
cat <<'BITRATE'

--- VIDEO BITRATE ---
Video bitrate controls how much upload bandwidth video uses.
Higher = more detail but requires a faster, more stable connection.
Lower = less bandwidth but more compression artifacts.
Illustrative starting points for experimentation (NOT YouTube minimums):
  400-800 kbps   - Very limited upload; try 360p / 24-30 FPS.
  800-1500 kbps  - Limited upload; try 480p / 30 FPS.
  1500-3000 kbps - Moderate upload; try 720p / 30 FPS.
  3000-6000 kbps - Better upload; try 720p / 30-60 FPS.
  6000+ kbps     - Faster upload; higher resolutions may work.
YouTube's published H.264 minimum is 400 kbps for 360p/480p
and 2000 kbps for 720p/30. Below-minimum settings may be rejected
or produce warnings. Check YouTube's current encoder guidance.
BITRATE
ask_pattern 'Video bitrate (kbps, e.g. 2500): ' '^[0-9]+$' bitrate
(( 10#$bitrate >= 100 && 10#$bitrate <= 50000 )) || { echo 'Video bitrate out of range (100-50000).'; exit 1; }
bitrate=$((10#$bitrate))
cat <<'AUDIO'

--- AUDIO BITRATE (AAC) ---
Higher bitrate gives audio more detail but uses more upload bandwidth.
  64 kbps  - Low bandwidth; noticeable quality compromises.
  96 kbps  - Bandwidth-saving compromise for speech and games.
  128 kbps - YouTube's recommended stereo audio bitrate.
  160 kbps - More detail, slightly more upload usage.
  192 kbps - Higher quality; more upload bandwidth required.
64/96/160/192 are selectable experiments, not YouTube recommendations.
AUDIO
while :; do
 read -r -p 'Audio bitrate (64/96/128/160/192 kbps): ' audiobitrate || exit 1
 case "$audiobitrate" in 64|96|128|160|192) break;; esac
 echo 'Choose one of the listed bitrates.'
done
# Conservative planning margin for network variability, not a guarantee.
total=$((bitrate + audiobitrate))
recommended=$(((total * 125 + 99) / 100))
printf '\nEstimated encoded bitrate: %s kbps (video + audio).\n' "$total"
printf 'Suggested minimum *stable* upload with 25%% headroom: ~%s kbps.\n' "$recommended"
echo 'Protocol overhead and fluctuations may increase actual bandwidth needs.'
echo 'YouTube recommends testing your upload speed before streaming.'

echo; echo '--- YOUTUBE LIVE ---'
read -r -s -p 'YouTube stream key (hidden): ' streamkey || exit 1
echo
[[ -n "$streamkey" && "$streamkey" != *[[:space:]]* ]] || { echo 'Invalid stream key.'; exit 1; }
# Do not write the key to disk. FFmpeg still receives the destination URL
# in its process arguments; a temporary file alone would NOT prevent that.
streamurl="rtmp://a.rtmp.youtube.com/live2/$streamkey"
echo; echo '--- REVIEW ---'
printf 'Capture: %s at %s FPS, offset %s\n' "$videoSize" "$fps" "$coordenadas"
printf 'Scaling: %s\nPreset: %s\nVideo bitrate: %s kbps\nAudio bitrate: %s kbps\n' "$resize" "$preset" "$bitrate" "$audiobitrate"
printf 'Microphone: %s\n' "$usemic"
ask_choice 'Start live stream now? (y/n): ' confirm
[[ "$confirm" == y ]] || { echo 'Canceled.'; exit 0; }
filter="[1:a]adelay=${delayms}|${delayms},volume=${volsystem}dB[system]"
if [[ "$usemic" == y ]]; then
 filter="[0:a]volume=${volmic}dB[mic];${filter};[mic][system]amix=inputs=2:duration=longest:normalize=0[audio_final]"
else
 filter="${filter};[system]anull[audio_final]"
fi
# Audio indices depend on whether microphone input is included.
args=()
if [[ "$usemic" == y ]]; then
 args+=(-thread_queue_size 512 -f pulse -i "$audiomic")
else
 filter="[0:a]adelay=${delayms}|${delayms},volume=${volsystem}dB[audio_final]"
fi
args+=(-thread_queue_size 512 -f pulse -i "$audiosistema")
video_index=1
[[ "$usemic" == y ]] && video_index=2
args+=(-thread_queue_size 512 -f x11grab -video_size "$videoSize" -framerate "$fps" -i "${display}+${coordenadas}")
echo 'Streaming. Press q in FFmpeg to stop.'
ffmpeg "${args[@]}" \
 -filter_complex "$filter" -map "$video_index:v" -map '[audio_final]' \
 -vf "$video_filter" -c:v libx264 -preset "$preset" -pix_fmt yuv420p \
 -b:v "${bitrate}k" -minrate "${bitrate}k" -maxrate "${bitrate}k" \
 -bufsize "$((bitrate * 2))k" -g "$((fps * 2))" -keyint_min "$((fps * 2))" -sc_threshold 0 \
 -c:a aac -b:a "${audiobitrate}k" -ar 44100 -ac 2 -f flv "$streamurl"
status=$?
unset streamkey streamurl
exit "$status"
