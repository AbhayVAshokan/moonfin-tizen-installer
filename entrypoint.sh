#!/bin/bash

DEFAULT_VARIANT="Regular"
LATEST_RELEASE_URL="https://github.com/Moonfin-Client/Smart-TV/releases/latest"

if [ -z "$1" ]; then
    echo "Please pass the IP address of your Samsung TV as part of the commandline arguments for this script.";
		echo ""
		echo "Usage: <tv ip> [release tag or tag url] [build variant: Legacy | Oblong | Regular]";
		echo "Example: 192.168.0.10 https://github.com/Moonfin-Client/Smart-TV/releases/tag/3.1.1 Regular";
		exit 1;
fi

TV_IP="$1";
TAG_URL="";
VARIANT="";
VARIANT_WAS_GIVEN="false";

# The release tag and the build variant are positional but interchangeable,
# so accept them in either order and tell them apart by their shape.
for arg in "${@:2}"; do
	if [[ $arg == http* || $arg =~ ^v?[0-9] ]]; then
		if [ -n "$TAG_URL" ]; then
			echo "Error: Received more than one release tag: $TAG_URL and $arg"
			exit 1
		fi
		TAG_URL="$arg"
	else
		if [ -n "$VARIANT" ]; then
			echo "Error: Received more than one build variant: $VARIANT and $arg"
			echo "Pick a single variant out of: Legacy, Oblong, Regular"
			exit 1
		fi
		VARIANT="$arg"
		VARIANT_WAS_GIVEN="true"
	fi
done

if [ -z "$VARIANT" ]; then
	VARIANT="$DEFAULT_VARIANT"
fi

VARIANT_LOWER=$(echo "$VARIANT" | tr '[:upper:]' '[:lower:]')
case "$VARIANT_LOWER" in
	legacy) VARIANT="Legacy" ;;
	oblong) VARIANT="Oblong" ;;
	regular) VARIANT="Regular" ;;
	*)
		echo "Error: Unknown build variant '$VARIANT'"
		echo "Available variants: Legacy, Oblong, Regular"
		echo "Default variant when none is given: $DEFAULT_VARIANT"
		exit 1
		;;
esac

if [ -z "$TAG_URL" ]; then
	FULL_TAG_URL=$(curl -sLI $LATEST_RELEASE_URL | grep -i 'location:' | sed -e 's/^[Ll]ocation: //g' | tr -d '\r');

	# Check if FULL_TAG_URL is not empty and valid
	if [ -z "$FULL_TAG_URL" ]; then
		echo "Error: Could not fetch the latest tag URL from $LATEST_RELEASE_URL"
		exit 1
	fi

	TAG=$(basename "$FULL_TAG_URL");
	echo "Tag URL not provided, using the latest available version: $TAG";
	echo "You can change it by passing tag URL as second argument for this script.";
elif [[ $TAG_URL == http* ]]; then
	# Extract the tag name from the provided TAG_URL
	TAG=$(basename "$TAG_URL")

	# Check if TAG is not empty
	if [ -z "$TAG" ]; then
		echo "Error: Could not extract the tag from the provided URL $TAG_URL"
		echo "Please provide a URL to the full release, for example: https://github.com/Moonfin-Client/Smart-TV/releases/tag/3.1.1"
  		echo "Otherwise, don't provide a URL and the latest version will be installed."
		exit 1
	fi
else
	# Bare release tag, for example: v3.1.1
	TAG="$TAG_URL"
fi

echo "Using built-in working certificates from Jellyfin setup."

# Release tags themselves never carry the 'v' prefix; some asset names do
BARE_TAG="${TAG#v}"
FILENAME="Moonfin_Tizen_${VARIANT}_v${BARE_TAG}.wgt"

# Same version in the other tag flavour, used as a fallback below
if [[ $TAG == v* ]]; then
	ALT_TAG="$BARE_TAG"
else
	ALT_TAG="v${TAG}"
fi

DOWNLOAD_BASE_URL="https://github.com/Moonfin-Client/Smart-TV/releases/download"

# Asset naming changed over the life of the project, so try the newest scheme first:
#   Moonfin_Tizen_Regular_v3.0.0.wgt         (3.0+)
#   Moonfin_Tizen_Regular_2.5.0.wgt          (2.5 - 2.11)
#   Moonfin-v2.3.0.wgt, Moonfin-v2.3.0-Legacy.wgt  (2.0 - 2.4, single build)
#   Moonfin.wgt                              (1.x, single build)
ASSET_NAMES=(
	"Moonfin_Tizen_${VARIANT}_v${BARE_TAG}.wgt"
	"Moonfin_Tizen_${VARIANT}_${BARE_TAG}.wgt"
)

if [ "$VARIANT" = "Legacy" ]; then
	ASSET_NAMES+=("Moonfin-v${BARE_TAG}-Legacy.wgt")
fi

ASSET_NAMES+=(
	"Moonfin-v${BARE_TAG}.wgt"
	"Moonfin.wgt"
)

CANDIDATE_URLS=()
for tag in "$TAG" "$ALT_TAG"; do
	for asset in "${ASSET_NAMES[@]}"; do
		CANDIDATE_URLS+=("${DOWNLOAD_BASE_URL}/${tag}/${asset}")
	done
done

echo ""
echo ""
echo "	Thanks to the Moonfin team for providing Moonfin Smart TV builds!";
echo "	These builds can be found at https://github.com/Moonfin-Client/Smart-TV";
echo ""
echo "	build variant: ${VARIANT}";
echo "	from release: $TAG";
echo ""
echo ""

echo "Attempting to connect to Samsung TV at IP address $TV_IP"
sdb connect $TV_IP

echo "Attempting to get the TV name..."
TV_NAME=$(sdb devices | grep -E 'device\s+\w+[-]?\w+' -o | sed 's/device//' - | xargs)

if [ -z "$TV_NAME" ]; then
    echo "We were unable to find the TV name.";
		exit 1;
fi
echo "Found TV name: $TV_NAME"

echo "Downloading Moonfin build for release: $TAG"
for asset in "${ASSET_NAMES[@]}"; do
	rm -f "$asset"
done
FILENAME=""

for url in "${CANDIDATE_URLS[@]}"; do
	candidate=$(basename "$url")
	wget -q --show-progress "$url"; echo ""

	if [ -s "$candidate" ]; then
		FILENAME="$candidate"
		break
	fi

	echo "Not available in this release: ${url#${DOWNLOAD_BASE_URL}/}"
done

if [ -z "$FILENAME" ]; then
	echo "Error: Could not download a Moonfin package for release $TAG"
	echo "Tried:"
	printf '	%s\n' "${CANDIDATE_URLS[@]}"
	exit 1
fi

case "$FILENAME" in
	*_${VARIANT}_*|*-${VARIANT}.wgt) ;;
	*)
		if [ "$VARIANT_WAS_GIVEN" = "true" ]; then
			echo "Release $TAG does not offer the '$VARIANT' build, installing ${FILENAME} instead."
		fi
		;;
esac

echo "Using Moonfin Tizen Build ${FILENAME}"

echo "Signing package using built-in working certificates"
tizen package -t wgt -s dev -- ${FILENAME}

echo "Attempting to install Moonfin ${FILENAME} from release: $TAG"
tizen install -n ${FILENAME} -t "$TV_NAME"
