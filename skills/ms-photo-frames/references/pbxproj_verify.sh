#!/bin/bash
# project.pbxproj の整合性を検証する (読み取り専用。保存は絶対に行わない)。
#   1. xcodebuild -list でパースできること
#   2. (ruby + xcodeproj gem があれば) 全 image.png 参照の real_path が実在すること
# 使い方: pbxproj_verify.sh [--workspace MirrorSnap.xcworkspace] [--project MirrorSnap.xcodeproj] [name.png ...]
#   name.png を渡すと、それらが登録済みで実在することも個別に報告する
set -u
WS="MirrorSnap.xcworkspace"; PROJ="MirrorSnap.xcodeproj"; NAMES=()
while [ $# -gt 0 ]; do
  case "$1" in
    --workspace) WS="$2"; shift 2;;
    --project) PROJ="$2"; shift 2;;
    *) NAMES+=("$1"); shift;;
  esac
done
rc=0
if xcodebuild -list -workspace "$WS" >/dev/null 2>/tmp/pbxproj_verify_err.txt; then
  echo "PARSE:ok"
else
  echo "PARSE:NG"; sed -n '1,10p' /tmp/pbxproj_verify_err.txt; rc=1
fi
if ruby -e 'require "xcodeproj"' >/dev/null 2>&1; then
  ruby - "$PROJ" "${NAMES[@]}" << 'RB'
require "xcodeproj"
proj_path = ARGV.shift
names = ARGV
proj = Xcodeproj::Project.open(proj_path)   # 読み取り専用: save は呼ばない
missing = 0; checked = 0
proj.files.each do |f|
  next unless f.path.to_s.end_with?(".png")
  checked += 1
  unless File.exist?(f.real_path)
    missing += 1
    puts "MISSING:#{f.hierarchy_path} -> #{f.real_path}"
  end
end
names.each do |n|
  refs = proj.files.select { |f| File.basename(f.path.to_s) == n }
  if refs.empty?
    puts "NAME:#{n}|REGISTERED:no"
  else
    refs.each { |f| puts "NAME:#{n}|REGISTERED:yes|PATH:#{f.real_path}|EXISTS:#{File.exist?(f.real_path) ? 'yes' : 'no'}" }
  end
end
puts "REALPATH:checked=#{checked}|missing=#{missing}"
exit(missing.zero? ? 0 : 2)
RB
  [ $? -eq 0 ] || rc=1
else
  echo "REALPATH:skipped (ruby xcodeproj gem not available)"
fi
exit $rc
