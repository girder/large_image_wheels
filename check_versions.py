#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = [
#     "packaging",
#     "requests",
#     "urllib3",
# ]
# ///

import functools
import re
import subprocess
import sys
import time

import packaging.version
import requests
import urllib3

urllib3.disable_warnings()

verbose = len([arg for arg in sys.argv[1:] if arg == '-v'])


@functools.lru_cache
def vsManifestIds(channelUrl):
    """
    The package ids of the Visual Studio manifest that a VS channel JSON
    points at (the channel only names the manifest; the toolchain versions
    live in the manifest's packages).  Shared by the msvc and winsdk
    entries, which the windows pipeline installs by version.
    """
    channel = getUrl(channelUrl, {}).json()
    manifest = next(entry for entry in channel['channelItems']
                    if entry['id'] == 'Microsoft.VisualStudio.Manifests.VisualStudio')
    return [pkg['id'] for pkg in getUrl(manifest['payloads'][0]['url'], {}).json()['packages']]


Packages = {
    'advancecomp': {
        'git': 'https://github.com/amadvance/advancecomp.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'armadillo': {
        'filelist': 'https://sourceforge.net/projects/arma/files/',
        're': r'armadillo-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)/download$',
    },
    'autoconf': {
        'altfilelist': [
            'https://mirror.csclub.uwaterloo.ca/gnu/autoconf/',
            'https://ftp.gnu.org/pub/gnu/autoconf/'],
        'filelist': 'https://ftpmirror.gnu.org/gnu/autoconf/',
        're': r'autoconf-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'bioformats': {
        'git': 'https://github.com/ome/bioformats.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # macos
    'bison': {
        'altfilelist': [
            'https://mirror.csclub.uwaterloo.ca/gnu/bison/',
            'https://ftp.gnu.org/pub/gnu/bison/'],
        'filelist': 'https://ftpmirror.gnu.org/gnu/bison/',
        're': r'bison-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'blosc': {
        'git': 'https://github.com/Blosc/c-blosc.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'boost': {
        'git': 'https://github.com/boostorg/boost.git',
        're': r'boost-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows.  The linux base image and macos have a system bzip2; the
    # windows build compiles it (ImageMagick, libarchive and freetype
    # link it there as on linux).
    'bzip2': {
        'filelist': 'https://sourceware.org/pub/bzip2/',
        're': r'bzip2-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.gz$',
    },
    # windows.  cargo-c (cargo cinstall for libimagequant and librsvg's C
    # library): the linux and macos builds `cargo install` it; windows
    # takes the prebuilt MSVC binary of the pinned release.
    'cargo-c': {
        'git': 'https://github.com/lu-zero/cargo-c.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'cairo': {
        'git': 'https://gitlab.freedesktop.org/cairo/cairo.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'cmake': {
        'git': 'https://github.com/Kitware/CMake.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'curl': {
        'git': 'https://github.com/curl/curl.git',
        're': r'curl-([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    # windows
    'delvewheel': {
        'pypi': 'delvewheel',
    },
    'cyrus-sasl': {
        'git': 'https://github.com/cyrusimap/cyrus-sasl.git',
        're': r'cyrus-sasl-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'fftw3': {
        'filelist': 'https://fftw.org/pub/fftw/',
        're': r'fftw-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'fitsio': {
        # 'filelist': 'https://heasarc.gsfc.nasa.gov/FTP/software/fitsio/c/',
        'git': 'https://github.com/HEASARC/cfitsio.git',
        're': r'cfitsio-([0-9]+\.[0-9]+(|\.[0-9]+))$',
        # 'insecure': True,
    },
    'fontconfig': {
        'git': 'https://gitlab.freedesktop.org/fontconfig/fontconfig.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'fossil': {
        'json': 'https://www.fossil-scm.org/index.html/juvlist',
        'keys': lambda data: [entry['name'] for entry in data],
        're': r'fossil-linux-x64-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'freetype': {
        'git': 'https://github.com/freetype/freetype.git',
        're': r'VER-([0-9]+\-[0-9]+(|\-[0-9]+))$',
    },
    'freexl': {
        'fossil': 'https://www.gaia-gis.it/fossil/freexl/timeline?n=10&r=trunk&ss=x',
        # 'filelist': 'https://www.gaia-gis.it/fossil/freexl/',
        # 're': r'freexl-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'fyba': {
        'gitsha': 'https://github.com/kartverket/fyba.git',
    },
    'fyba-release': {
        'git': 'https://github.com/kartverket/fyba.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'gdal': {
        'git': 'https://github.com/OSGeo/gdal.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'gdal-pypi': {
        'pypi': 'GDAL',
    },
    'gdal-sha': {
        'gitsha': 'https://github.com/OSGeo/gdal.git',
    },
    'gdal-source': {
        'text': 'https://raw.githubusercontent.com/OSGeo/gdal/master/gcore/gdal_version.h.in',
        'keys': lambda data: [
            re.search(r'define GDAL_VERSION_MAJOR[ ]+([0-9]+)', data)[1] + '.' +
            re.search(r'define GDAL_VERSION_MINOR[ ]+([0-9]+)', data)[1] + '.' +
            re.search(r'define GDAL_VERSION_REV[ ]+([0-9]+)', data)[1]
        ],
    },
    'giflib': {
        'filelist': 'https://sourceforge.net/projects/giflib/files/giflib-6.x',
        're': r'giflib-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.gz\/download',
    },
    # windows.  The release tag without its v (2.56.0.windows.4); GitHub's
    # latest-release redirect avoids the rate-limited API, and the windows
    # pipeline derives the PortableGit asset name from the tag.
    'git-for-windows': {
        'filelist': 'https://github.com/git-for-windows/git/releases/latest',
        're': r'/releases/tag/v([0-9]+\.[0-9]+\.[0-9]+\.windows\.[0-9]+)$',
    },
    'glib': {
        'git': 'https://github.com/GNOME/glib.git',
        're': r'/([0-9]+\.[0-9]+(|\.[0-9]+)(|\.[0-9]+))$',
    },
    'glymur': {
        'git': 'https://github.com/quintusdias/glymur.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+)(|-[0-9]+)(|\.?post[0-9]+))$',
        # 're': r'v([0-9]+\.[0-9]+(|\.[0-9]+)(|-[0-9]+))$',
    },
    'glymur-pypi': {
        'pypi': 'glymur',
    },
    'gobject-introspection': {
        'git': 'https://github.com/GNOME/gobject-introspection.git',
        're': r'/([0-9]+\.[0-9]+(|\.[0-9]+)(|\.[0-9]+))$',
    },
    'harfbuzz': {
        'git': 'https://github.com/harfbuzz/harfbuzz.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'hdf4': {
        'git': 'https://github.com/HDFGroup/hdf4.git',
        're': r'hdf-([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    'hdf5': {
        'git': 'https://github.com/HDFGroup/hdf5.git',
        're': r'hdf5-([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    'highfive': {
        'git': 'https://github.com/highfive-devs/highfive.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'icu4c': {
        'git': 'https://github.com/unicode-org/icu.git',
        're': r'release-([0-9]+-[0-9]+(|-[0-9]+))$',
    },
    'imagemagick': {
        'git': 'https://github.com/ImageMagick/ImageMagick.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+)(|-[0-9]+))$',
    },
    'jbigkit': {
        'filelist': 'https://www.cl.cam.ac.uk/~mgk25/jbigkit/download/',
        're': r'jbigkit-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'jpeg-xl': {
        'git': 'https://github.com/libjxl/libjxl.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'json-c': {
        'git': 'https://github.com/json-c/json-c.git',
        're': r'json-c-([0-9]+\.[0-9]+(|-[0-9]+))$',
    },
    'jxrlib': {
        'git': 'https://github.com/4creators/jxrlib.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'kealib': {
        'git': 'https://github.com/ubarsc/kealib.git',
        're': r'kealib-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'krb5': {
        'git': 'https://github.com/krb5/krb5.git',
        're': r'krb5-([0-9]+\.[0-9]+(|\.[0-9]+))-final$',
    },
    'lapack': {
        'git': 'https://github.com/Reference-LAPACK/lapack.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'lcms2': {
        'git': 'https://github.com/mm2/Little-CMS.git',
        're': r'lcms([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'lerc': {
        'git': 'https://github.com/Esri/lerc.git',
        're': r'\/v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libaec': {
        'git': 'https://github.com/MathisRosenhauer/libaec.git',
        're': r'\/v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libaio': {
        # 'git': 'https://pagure.io/libaio.git',
        'git': 'https://github.com/yugabyte/libaio.git',
        're': r'libaio-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libarchive': {
        'git': 'https://github.com/libarchive/libarchive.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libavif': {
        'git': 'https://github.com/AOMediaCodec/libavif.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libbrotli': {
        'git': 'https://github.com/google/brotli.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libde265': {
        'git': 'https://github.com/strukturag/libde265.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libdeflate': {
        'git': 'https://github.com/ebiggers/libdeflate.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libexif': {
        'git': 'https://github.com/libexif/libexif.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libexpat': {
        'git': 'https://github.com/libexpat/libexpat.git',
        're': r'R_([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    'libffi': {
        'git': 'https://github.com/libffi/libffi.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libgeos': {
        'git': 'https://github.com/libgeos/geos.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libgeotiff': {
        'git': 'https://github.com/OSGeo/libgeotiff.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libgta': {
        'git': 'https://github.com/marlam/gta-mirror.git',
        're': r'libgta-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libheif': {
        'git': 'https://github.com/strukturag/libheif.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libhwy': {
        'git': 'https://github.com/google/highway.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libiconv': {
        'altfilelist': [
            'https://mirror.csclub.uwaterloo.ca/gnu/libiconv/',
            'https://ftp.gnu.org/pub/gnu/libiconv/'],
        'filelist': 'https://ftpmirror.gnu.org/gnu/libiconv/',
        're': r'libiconv-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'libidn2': {
        'altfilelist': [
            'https://mirror.csclub.uwaterloo.ca/gnu/libidn/',
            'https://ftp.gnu.org/gnu/libidn/'],
        'filelist': 'https://ftpmirror.gnu.org/gnu/libidn/',
        're': r'libidn2-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'libimagequant': {
        'git': 'https://github.com/ImageOptim/libimagequant.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+)(|\.[0-9]+))$',
    },
    'libjpeg-turbo': {
        'git': 'https://github.com/libjpeg-turbo/libjpeg-turbo.git',
        # 're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
        # Don't allow 2.1.90
        're': r'\/([0-9]+\.[0-9]+(|\.[0-9]|\.[0-8][0-9]+))$',
    },
    'libmemcached': {
        # 'filelist': 'https://launchpad.net/libmemcached/+download',
        # 're': r'libmemcached-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
        'git': 'https://github.com/memcachier/libmemcached.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libnsl': {
        'git': 'https://github.com/thkukuk/libnsl.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libopendrive': {
        'git': 'https://github.com/DLR-TS/libOpenDRIVE.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+)-gdal)$',
    },
    'libpng': {
        'git': 'https://github.com/glennrp/libpng.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libpsl': {
        'git': 'https://github.com/rockdaboot/libpsl.git',
        're': r'\/([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'librasterlite2': {
        'fossil': 'https://www.gaia-gis.it/fossil/librasterlite2/timeline?n=10&r=trunk&ss=x',
        # 'filelist': 'https://www.gaia-gis.it/fossil/librasterlite2/',
        # 're': r'librasterlite2-([0-9]+\.[0-9]+(|\.[0-9]+)(|-beta[0-9]+)).tar.(gz|xz)$',
    },
    'libraw': {
        'git': 'https://github.com/LibRaw/LibRaw.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'librsvg': {
        'git': 'https://github.com/GNOME/librsvg.git',
        're': r'/([0-9]+\.[0-9]+(|\.[0-9]+)(|\.[0-9]+))$',
    },
    'librttopo': {
        # 'git': 'https://git.osgeo.org/gitea/rttopo/librttopo.git',
        'git': 'https://gitlab.com/rttopo/rttopo.git',
        're': r'librttopo-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'librttopo-sha': {
        'gitsha': 'https://gitlab.com/rttopo/rttopo.git',
    },
    'libspatialite': {
        'fossil': 'https://www.gaia-gis.it/fossil/libspatialite/timeline?n=10&r=trunk&ss=x',
        # 'filelist': 'https://www.gaia-gis.it/fossil/libspatialite/',
        # 're': r'libspatialite-([0-9]+\.[0-9]+(|\.[0-9]+)(|[a-z])).tar.(gz|xz)$',
    },
    'libssh2': {
        'git': 'https://github.com/libssh2/libssh2.git',
        're': r'libssh2-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libtiff': {
        'git': 'https://gitlab.com/libtiff/libtiff.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libtirpc': {
        'git': 'https://github.com/alisw/libtirpc.git',
        're': r'libtirpc-([0-9]+-[0-9]+(|-[0-9]+(|-rc[0-9]+)))$',
    },
    'libvips': {
        'git': 'https://github.com/libvips/libvips.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libwebp': {
        'git': 'https://github.com/webmproject/libwebp.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libxcrypt': {
        'git': 'https://github.com/besser82/libxcrypt.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libxml2': {
        'git': 'https://github.com/GNOME/libxml2.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'libzip': {
        'git': 'https://github.com/nih-at/libzip.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'llvm': {
        'json': 'https://api.github.com/repos/llvm/llvm-project/releases',
        'keys': lambda data: [asset['name'] for release in data for asset in release['assets']],
        're': r'^clang\+llvm-([0-9]+\.[0-9]+\.[0-9]+)-x86_64-pc-windows-msvc\.tar\.xz$',
    },
    'lz4': {
        'git': 'https://github.com/lz4/lz4.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'manylinux_2_28_x86_64': {
        # See also https://github.com/pypa/manylinux
        'json': 'https://quay.io/api/v1/repository/pypa/manylinux_2_28_x86_64?includeTags=true',
        'keys': lambda data: [data['tags']['latest']['manifest_digest']],
        're': r':([0-9a-fA-F]+)$',
    },
    'manylinux_2_28_aarch64': {
        'json': 'https://quay.io/api/v1/repository/pypa/manylinux_2_28_aarch64?includeTags=true',
        'keys': lambda data: [data['tags']['latest']['manifest_digest']],
        're': r':([0-9a-fA-F]+)$',
    },
    'mapnik-sha': {
        'gitsha': 'https://github.com/mapnik/mapnik.git',
    },
    'mapnik-release': {
        'git': 'https://github.com/mapnik/mapnik.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'matio': {
        'git': 'https://github.com/tbeu/matio.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'meson': {
        'pypi': 'meson',
    },
    'minizip': {
        'git': 'https://github.com/zlib-ng/minizip-ng.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # MrSID's listing of versions is behind an agreement page, which prevents
    # easily checking the version.
    # 'mrsid': {
    #     'filelist': 'https://www.extensis.com/support/developers-sdk-version-downloads',
    #     're': r'MrSID_DSDK-([0-9]+\.[0-9]+(|\.[0-9]+(|\.[0-9]+)))-rhel[0-9]+.x86-64.gcc[0-9]+\.(tar\.gz|zip)$',  # noqa
    # },
    # windows.  The MSVC toolset and Windows SDK versions in the current VS
    # 2022 manifest; windows/build_wheels.ps1 installs them by version.
    'msvc': {
        'json': 'https://aka.ms/vs/17/release/channel',
        'keys': lambda data: vsManifestIds('https://aka.ms/vs/17/release/channel'),
        # The manifest's package version (14.44.17.14: toolset 14.44 of VS
        # 17.14), not the toolset's own build number (14.44.35207).
        're': r'^Microsoft\.VC\.([0-9]+(\.[0-9]+)+)\.Tools\.HostX64\.TargetX64\.base$',
    },
    'mysql': {
        # 'filelist': 'https://dev.mysql.com/downloads/mysql/?tpl=version&os=src',
        # 're': r'mysql-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)(&|$)',
        'git': 'https://github.com/mysql/mysql-server.git',
        're': r'mysql-([0-9]+\.[0-9]+(|\.[0-9]+|\.[0-9]+\.[0-9]+))$',
    },
    # windows
    'nasm': {
        'filelist': 'https://www.nasm.us/pub/nasm/releasebuilds/',
        're': r'^([0-9]+\.[0-9]+(|\.[0-9]+))/$',
    },
    'netcdf': {
        'git': 'https://github.com/Unidata/netcdf-c.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'nifti': {
        'git': 'https://github.com/NIFTI-Imaging/nifti_clib.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows
    'ninja': {
        'git': 'https://github.com/ninja-build/ninja.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'ogdi': {
        'git': 'https://github.com/libogdi/ogdi.git',
        're': r'ogdi_([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    'openblas': {
        'git': 'https://github.com/xianyi/OpenBLAS.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'openexr': {
        'git': 'https://github.com/AcademySoftwareFoundation/openexr.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'openjpeg': {
        'git': 'https://github.com/uclouvain/openjpeg.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'openldap': {
        # 'git': 'https://git.openldap.org/openldap/openldap.git',
        'git': 'https://github.com/openldap/openldap.git',
        're': r'OPENLDAP_REL_ENG_([0-9]+_[0-9]+(|_[0-9]+))$',
    },
    'openmpi': {
        # building from git is too slow
        'git': 'https://github.com/open-mpi/ompi.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
        # 'filelist': 'https://www.open-mpi.org/software/ompi/v5.0/',
        # 're': r'openmpi-([0-9]+\.[0-9]+(|\.[0-9]+)).tar.(gz|xz)$',
    },
    'openslide': {
        'git': 'https://github.com/openslide/openslide.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'openslide-python': {
        'git': 'https://github.com/openslide/openslide-python.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'openslide-python-sha': {
        'gitsha': 'https://github.com/openslide/openslide-python.git',
    },
    'openslide-python-pypi': {
        'pypi': 'openslide-python',
    },
    'openslide-sha': {
        'gitsha': 'https://github.com/openslide/openslide.git',
    },
    'openssl': {
        'git': 'https://github.com/openssl/openssl.git',
        're': r'openssl-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'orc': {
        'git': 'https://github.com/GStreamer/orc.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pango': {
        'git': 'https://github.com/GNOME/pango.git',
        're': r'/([0-9]+\.[0-8][0-9]*(|\.[0-9]+)(|\.[0-9]+))$',
    },
    'parallel-netcdf': {
        'git': 'https://github.com/Parallel-NetCDF/PnetCDF.git',
        're': r'checkpoint\.([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'patchelf': {
        'git': 'https://github.com/NixOS/patchelf.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # macos
    'pcre2': {
        'git': 'https://github.com/PCRE2Project/pcre2.git',
        're': r'pcre2-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pixman': {
        'git': 'https://gitlab.freedesktop.org/pixman/pixman.git',
        're': r'pixman-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pkgconf': {
        'git': 'https://github.com/pkgconf/pkgconf.git',
        're': r'pkgconf-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # The windows build takes pkgconf from pypi's wheels, whose releases
    # trail the upstream tags.
    'pkgconf-pypi': {
        'pypi': 'pkgconf',
    },
    'poppler': {
        'git': 'https://gitlab.freedesktop.org/poppler/poppler.git',
        're': r'poppler-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'postgresql': {
        'filelist': 'https://ftp.postgresql.org/pub/source/',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))\/$',
    },
    'proj4': {
        'git': 'https://github.com/OSGeo/proj.4.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # 'proj-data': {
    #     'git': 'https://github.com/OSGeo/PROJ-data.git',
    #     're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    # },
    # 'psutil': {
    #     'git': 'https://github.com/giampaolo/psutil.git',
    #     're': r'release-([0-9]+\.[0-9]+(|\.[0-9]+))$',
    # },
    'pylibmc': {
        'git': 'https://github.com/lericson/pylibmc.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pylibtiff': {
        'git': 'https://github.com/pearu/pylibtiff.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pylibtiff-sha': {
        'gitsha': 'https://github.com/pearu/pylibtiff.git',
    },
    'pylibtiff-pypi': {
        'pypi': 'libtiff',
    },
    'pyproj4': {
        'git': 'https://github.com/pyproj4/pyproj.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'pyproj4-pypi': {
        'pypi': 'pyproj',
    },
    'python-bioformats': {
        'git': 'https://github.com/CellProfiler/python-bioformats.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'python-mapnik-sha': {
        'gitsha': 'https://github.com/mapnik/python-mapnik.git',
    },
    'python-mapnik-pypi': {
        'pypi': 'mapnik',
    },
    'python-javabridge': {
        'git': 'https://github.com/CellProfiler/python-javabridge.git',
        're': r'([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'python-javabridge-pypi': {
        'pypi': 'python-javabridge',
    },
    'pyvips': {
        'git': 'https://github.com/libvips/pyvips.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows.  The rust toolchain (librsvg, libimagequant): the linux and
    # macos builds take rustup's current stable; windows installs the
    # pinned release's standalone rustc/cargo/rust-std tarballs.
    'rust': {
        'git': 'https://github.com/rust-lang/rust.git',
        're': r'/([0-9]+\.[0-9]+\.[0-9]+)$',
    },
    # 'pyvips-sha': {
    #     'gitsha': 'https://github.com/libvips/pyvips.git',
    # },
    'pyvips-pypi': {
        'pypi': 'pyvips',
    },
    'sqlite': {
        'text': 'https://www.sqlite.org/download.html',
        'keys': lambda data: ['.'.join(re.search(
            r'([0-9]{4})\/sqlite-autoconf-([0-9]+).tar.(gz|xz)', data).groups()[:2])],
    },
    # macos
    # windows.  Strawberry Perl's portable zip, for the builds whose own
    # build systems are perl scripts there (OpenSSL's Configure,
    # PostgreSQL's meson); the tag carries the version without its dots
    # (SP_54231_64bit is 5.42.3.1), and windows/build_wheels.ps1 restores
    # them.
    'strawberry-perl': {
        'git': 'https://github.com/StrawberryPerl/Perl-Dist-Strawberry.git',
        're': r'SP_([0-9]+)_64bit$',
    },
    'swig': {
        'git': 'https://github.com/swig/swig.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'strip-nondeterminism': {
        'git': 'https://github.com/esoule/strip-nondeterminism.git',
        're': r'(0\.[0-9]+(|\.[0-9]+))$',
    },
    'superlu': {
        'git': 'https://github.com/xiaoyeli/superlu.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows.  The Windows SDK build number (10.0.<build>.0) offered by the
    # VS 2022 manifest; see msvc.
    'winsdk': {
        'json': 'https://aka.ms/vs/17/release/channel',
        'keys': lambda data: vsManifestIds('https://aka.ms/vs/17/release/channel'),
        're': r'^Microsoft\.VisualStudio\.Component\.Windows1[01]SDK\.([0-9]+)$',
    },
    'xerces-c': {
        'git': 'https://github.com/apache/xerces-c.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows.  The iconv the gaia-gis libraries and GDAL link there (the
    # linux build has glibc's, macos the system's).
    'win-iconv': {
        'git': 'https://github.com/win-iconv/win-iconv.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # windows.  bison and flex for mysql's and postgresql's builds (the
    # linux base image and macos have them).
    'winflexbison': {
        'git': 'https://github.com/lexxmark/winflexbison.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'xz': {
        'git': 'https://github.com/tukaani-project/xz.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'zlib': {
        'git': 'https://github.com/madler/zlib.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'zlib-ng': {
        'git': 'https://github.com/zlib-ng/zlib-ng.git',
        're': r'\/([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    'zstd': {
        'git': 'https://github.com/facebook/zstd.git',
        're': r'v([0-9]+\.[0-9]+(|\.[0-9]+))$',
    },
    # The JDK bundled in the javabridge wheels on every platform: the latest
    # LTS Zulu (Azul publishes every platform's build of a release under one
    # version).  The query returns the latest build of every LTS major, so
    # the entry with the highest java_version is picked here (the version
    # strings don't compare as versions); the -ca-crac- builds are skipped.
    'zulu': {
        'json': ('https://api.azul.com/metadata/v1/zulu/packages/'
                 '?availability=true&os=macos&arch=aarch64&support_term=lts'
                 '&release_status=ga&latest=true&java_package_type=jdk'
                 '&javafx_bundled=false&archive_type=tar.gz'),
        'keys': lambda data: [max(
            (entry for entry in data if '-ca-jdk' in entry['name']),
            key=lambda entry: entry['java_version'])['name']],
        're': r'zulu(.+-ca-jdk[0-9.]+)-macosx_aarch64\.tar\.gz$',
    },
}


def compareVersions(a, b):  # noqa
    try:
        av = packaging.version.parse(a)
    except Exception:
        try:
            av = packaging.version.parse(a.replace('_', '.').replace('-', '.'))
        except Exception:
            av = a
    try:
        bv = packaging.version.parse(b)
    except Exception:
        try:
            bv = packaging.version.parse(b.replace('_', '.').replace('-', '.'))
        except Exception:
            bv = b
    if isinstance(av, str) and not isinstance(bv, str):
        return -1
    if not isinstance(av, str) and isinstance(bv, str):
        return 1
    try:
        if av.is_prerelease != bv.is_prerelease:
            return -1 if av.is_prerelease else 1
    except Exception:
        pass
    if av < bv:
        return -1
    if av > bv:
        return 1
    return 0


session = None


def getSession(new=False):
    global session

    if new or not session:
        session = requests.Session()
        retries = urllib3.util.retry.Retry(
            total=10, backoff_factor=0.1, status_forcelist=[104, 500, 502, 503, 504])
        session.mount('http://', requests.adapters.HTTPAdapter(max_retries=retries))
        session.mount('https://', requests.adapters.HTTPAdapter(max_retries=retries))
    return session


def getUrl(url, pkginfo, fallback=None):  # noqa
    """
    Use a session to get a url.  If it fails, retry with a new session.  If
    that fails, retry without a session.
    """
    param = {'verify': False} if pkginfo.get('insecure') else {}
    try:
        if verbose >= 2:
            print(f'try {url}')
        resp = getSession().get(url, **param)
        if 200 <= resp.status_code < 400:
            return resp
    except Exception:
        pass
    try:
        if verbose >= 2:
            print(f'retry {url}')
        resp = getSession(True).get(url, **param)
        if 200 <= resp.status_code < 400:
            return resp
    except Exception:
        pass
    try:
        if verbose >= 2:
            print(f'retry without session {url}')
        resp = requests.get(url, **param)
        if 200 <= resp.status_code < 400:
            return resp
    except Exception:
        pass
    if fallback:
        secondary = None
        if isinstance(fallback, list):
            secondary = fallback[1:] or None
            fallback = fallback[0]
        if verbose >= 2:
            print(f'retry fallback {url}')
        return getUrl(fallback, pkginfo, fallback=secondary)
    msg = f'Failed to get {url}'
    raise Exception(msg)


# This can be imported into Chrome
if len(sys.argv) >= 2 and sys.argv[1] == 'bookmarks':
    print("""<!DOCTYPE NETSCAPE-Bookmark-file-1>
  <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
  <TITLE>Bookmarks</TITLE>
  <H1>Bookmarks</H1>
  <DL><p>
    <DT><H3>LIW Sources</H3>
    <DL><p>""")
    for key, value in Packages.items():
        url = ([v for v in value.values() if isinstance(v, str) and 'http' in v] + [''])[0]
        if url:
            print('      <DT><A HREF="%s">%s</A>' % (url, key))
    print("""      </DL><p>
      </DL><p>""")
    sys.exit(0)

failures = False
for pkg in sorted(Packages):  # noqa
    if any(val for val in sys.argv[1:] if not val.startswith('-')):
        check = any(val in pkg for val in sys.argv[1:] if not val.startswith('-'))
        if not check:
            continue
    try:
        pkginfo = Packages[pkg]
        entries = None
        versions = None
        if 'filelist' in pkginfo:
            data = getUrl(pkginfo['filelist'], pkginfo, pkginfo.get('altfilelist')).text
            if verbose >= 2:
                print(pkg, 'filelist data', data)
            data = data.replace('<A ', '<a ').replace('HREF="', 'href="')
            entries = [
                entry.split('href="', 1)[-1].split('"')[0] for entry in data.split('<a ')[1:]]
            if verbose >= 1:
                print(pkg, 'filelist entries', entries)
        elif 'fossil' in pkginfo:
            data = getUrl(pkginfo['fossil'], pkginfo).text
            if verbose >= 2:
                print(pkg, 'fossil data', data)
            entries = [entry.split(']<')[0]
                       for entry in data.split('<span class="timelineHistDsp">[')[1:]]
            if verbose >= 1:
                print(pkg, 'fossil entries', entries)
        elif 'git' in pkginfo:
            cmd = ['git', 'ls-remote', '--refs', '--tags', pkginfo['git']]
            for retries in range(10, -1, -1):
                try:
                    entries = [entry for entry in
                               subprocess.check_output(cmd, timeout=15).decode('utf8').split('\n')
                               if '/' in entry]
                    break
                except Exception:
                    if retries:
                        time.sleep(1)
                    else:
                        raise
            if verbose >= 1:
                print(pkg, 'git entries', entries)
        elif 'gitsha' in pkginfo:
            cmd = ['git', 'ls-remote', pkginfo['gitsha'], pkginfo.get('branch', 'HEAD')]
            for retries in range(10, -1, -1):
                try:
                    versions = [subprocess.check_output(cmd, timeout=15).decode('utf8').split()[0]]
                    break
                except Exception:
                    if retries:
                        time.sleep(1)
                    else:
                        raise
            if verbose >= 1:
                print(pkg, 'gitsha versions', versions)
        elif 'json' in pkginfo:
            data = getUrl(pkginfo['json'], pkginfo).json()
            if verbose >= 2:
                print(pkg, 'json data', data)
            entries = pkginfo['keys'](data)
            if verbose >= 1:
                print(pkg, 'json entries', entries)
        elif 'pypi' in pkginfo:
            url = 'https://pypi.python.org/pypi/%s/json' % pkginfo['pypi']
            releases = getUrl(url, pkginfo).json()['releases']
            if verbose >= 2:
                print(pkg, 'pypi releases', releases)
            versions = sorted(releases, key=functools.cmp_to_key(compareVersions))
            if verbose >= 1:
                print(pkg, 'pypi versions', versions)
        elif 'text' in pkginfo:
            data = getUrl(pkginfo['text'], pkginfo).content.decode('utf8')
            if verbose >= 2:
                print(pkg, 'text data', data)
            entries = pkginfo['keys'](data)
            if verbose >= 1:
                print(pkg, 'text entries', entries)
        if 're' in pkginfo:
            entries = [entry for entry in entries if re.search(pkginfo['re'], entry)]
            if verbose >= 2:
                print(pkg, 're entries', entries)
            versions = [re.search(pkginfo['re'], entry).group(1) for entry in entries]
            if verbose >= 2:
                print(pkg, 're versions', versions)
            versions.sort(key=functools.cmp_to_key(compareVersions))
        if 'subre' in pkginfo:
            pversions = versions
            for pos in range(-1, -len(pversions) - 1, -1):
                data = getUrl(pkginfo['filelist'] + pkginfo['sub'](pversions[pos]), pkginfo).text
                if verbose >= 2:
                    print(pkg, 'subre data', data)
                data = data.replace('<A ', '<a ').replace('HREF="', 'href="')
                entries = [entry.split('href="', 1)[-1].split('"')[0]
                           for entry in data.split('<a ')[1:]]
                if verbose >= 2:
                    print(pkg, 'subre entries', entries)
                entries = [entry for entry in entries if re.search(pkginfo['subre'], entry)]
                versions = [re.search(pkginfo['subre'], entry).group(1) for entry in entries]
                if verbose >= 2:
                    print(pkg, 'subre versions', versions)
                versions.sort(key=functools.cmp_to_key(compareVersions))
                if len(versions):
                    break
        if versions is None and entries:
            versions = entries
            if verbose >= 2:
                print(pkg, 'entries versions', versions)
        if versions is None or not len(versions):
            print('%s -- failed to get versions' % pkg)
        else:
            print('%s %s' % (pkg, versions[-1]))
    except Exception:
        import traceback

        print('Exception getting %s\n%s' % (pkg, traceback.format_exc()))
        failures = True
if failures:
    sys.exit(1)
