#!/bin/bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

suite=${1:?Debian suite required}
arch=${2:?Debian architecture required}
directory=$(realpath "${3:?artifact directory required}")
. /etc/os-release
test "$ID" = debian
test "$VERSION_CODENAME" = "$suite"
test "$(dpkg --print-architecture)" = "$arch"

shopt -s nullglob
packages=("$directory"/dist2land_*_"$arch".deb)
test "${#packages[@]}" -eq 1
runtime=${packages[0]}
test "$(dpkg-deb -f "$runtime" Package)" = dist2land
test "$(dpkg-deb -f "$runtime" Architecture)" = "$arch"
version=$(dpkg-deb -f "$runtime" Version)

apt-get update
apt-get install -y --no-install-recommends "$runtime"
test "$(dpkg-query -W -f='${Version}' dist2land)" = "$version"
test -x /usr/bin/dist2land
test -s /usr/share/dist2land/providers.ini

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"
dist2land --help > "$work/help"
grep -qi 'dist2land' "$work/help"
dist2land providers > "$work/providers"
grep -qi 'osm' "$work/providers"
if dist2land distance --lat 36.84 --lon -62.42 2> "$work/no-provider"; then
    exit 1
fi
grep -q 'No providers installed' "$work/no-provider"

# Exercise the installed GDAL backend with a local shoreline fixture.
apt-get install -y --no-install-recommends gdal-bin
land="$XDG_CACHE_HOME/dist2land/providers/osm/extracted"
mkdir -p "$land"
cat > "$work/land.geojson" <<'EOF'
{"type":"FeatureCollection","features":[{"type":"Feature","properties":{},"geometry":{"type":"Polygon","coordinates":[[[-1,-1],[1,-1],[1,1],[-1,1],[-1,-1]]]}}]}
EOF
ogr2ogr -f 'ESRI Shapefile' "$land/land_polygons.shp" "$work/land.geojson"
dist2land distance --lat 0 --lon 0 --json > "$work/distance.json"
grep -Fq '"distance_m":0.000' "$work/distance.json"
grep -Fq '"in_land":true' "$work/distance.json"

if [[ "$arch" = amd64 ]]; then
    source_package="$directory/dist2land-src_${version}_all.deb"
    apt-get install -y --no-install-recommends dpkg-dev "$source_package"
    test "$(dpkg-query -W -f='${Architecture} ${Version}' dist2land-src)" = "all $version"
    source_dir=/usr/src/dist2land
    cmp "$source_dir/dist2land_$version.dsc" "$directory/dist2land_$version.dsc"
    cmp "$source_dir/dist2land_$version.tar.xz" "$directory/dist2land_$version.tar.xz"
    dpkg-source --require-strong-checksums -x "$source_dir/dist2land_$version.dsc" "$work/dist2land"
    test -s "$work/dist2land/src/main.cpp"
    test "$(dpkg-parsechangelog -l "$work/dist2land/debian/changelog" -S Version)" = "$version"
fi
