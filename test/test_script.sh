#!/usr/bin/env bash

set -e

export CPL_DEBUG=ON
export OGR_CT_DEBUG=ON

. /etc/profile || true

# The macos harness runs this script once per python version inside a single
# VM; LIW_PYTHON_BIN_DIR names the bin directory of the interpreter under
# test so that python3 (and the venv created from it) is that interpreter
# even after /etc/profile resets PATH.  Unset on linux.
if [ -n "${LIW_PYTHON_BIN_DIR:-}" ]; then
  export PATH="$LIW_PYTHON_BIN_DIR:$PATH"
fi

# Check for undefined variables only after setting the profile
set -u

# $([ $(arch) != "aarch64" ] || python3 -c 'import sys;sys.exit(not (sys.version_info >= (3, 9)))')
# Each TEST_* flag combines the interpreter-feature conditions with a check
# that the corresponding wheel is present in the wheelhouse.  On linux every
# wheel is present, so the gates reduce to the interpreter conditions; on
# partial wheelhouses (e.g. the macos build, which currently produces only
# some of the packages) the tests for absent wheels are skipped instead of
# failing to install, or worse, silently installing a pypi wheel instead of
# ours.  tart_build.sh validates the expected wheels before the test runs,
# so a missing wheel here means a package was not requested, not that a
# build silently failed.
WHEELHOUSE="${1:-/wheels}"
have_wheel() { [ -n "$(ls "$WHEELHOUSE"/"$1"*.whl 2>/dev/null)" ]; }

TEST_BIOFORMATS=$(have_wheel python_bioformats && echo true || echo false)
TEST_GDAL=$(have_wheel GDAL && echo true || echo false)
TEST_GLYMUR=$(python3 -c 'import sys, sysconfig;sys.exit(sys.version_info < (3, 10) or sysconfig.get_config_var("Py_GIL_DISABLED") == 1)' && have_wheel Glymur && echo true || echo false)
TEST_JAVABRIDGE=$(python3 -c 'import sys, sysconfig;sys.exit(sysconfig.get_config_var("Py_GIL_DISABLED") == 1 and sys.version_info < (3, 14))' && have_wheel python_javabridge && echo true || echo false)
TEST_MAPNIK=$(python3 -c 'import sys, sysconfig;sys.exit(sys.version_info < (3, 11))' && have_wheel mapnik && echo true || echo false)
TEST_OPENSLIDE=$(python3 -c 'import sys, sysconfig;sys.exit(sys.version_info < (3, 10))' && have_wheel openslide_python && echo true || echo false)
TEST_PYLIBMC=$(python3 -c 'import sys, sysconfig;sys.exit(sys.version_info < (3, 11))' && have_wheel pylibmc && echo true || echo false)
TEST_PYLIBTIFF=$(have_wheel pylibtiff && echo true || echo false)
TEST_PYVIPS=$(python3 -c 'import sys, sysconfig;sys.exit(sysconfig.get_config_var("Py_GIL_DISABLED") == 1 and sys.version_info < (3, 14))' && have_wheel pyvips && echo true || echo false)

find /etc/apt/sources.list.d -type f -exec sed -i 's|http://|https://|g' {} \+ 2>/dev/null || true
sed -i -e 's/^mirrorlist=/#mirrorlist=/' -e 's|^# baseurl=|baseurl=|' /etc/yum.repos.d/almalinux*.repo 2>/dev/null || true
find /etc/yum.repos.d -type f -exec sed -i 's|http://|https://|g' {} \+ 2>/dev/null || true
find /etc/zypp/repos.d -type f -exec sed -i 's|http://|https://|g' {} \+  2>/dev/null || true

if curl --version 2>/dev/null >/dev/null; then true; else
  if apt-get --help 2>/dev/null >/dev/null; then
    apt-get update -q -q
    apt-get install -y -q -q curl
  elif yum --help 2>/dev/null >/dev/null; then
    yum install -y curl
  elif zypper --help 2>/dev/null >/dev/null; then
    zypper install -y curl
  fi
fi

# Download a sample file into the current directory.  If LIW_TEST_CACHE
# names a directory, the file is copied from there when present and cached
# there after the first download, so that repeated runs (the macos test
# harness runs this script once per python in one VM) do not re-download
# the sample files.  Unset, this behaves like a plain curl download.
dl() { # dl <url> <outfile>
  if [ -n "${LIW_TEST_CACHE:-}" ] && [ -f "$LIW_TEST_CACHE/$2" ]; then
    cp "$LIW_TEST_CACHE/$2" "$2"
  else
    curl --silent --retry 5 -L -o "$2" "$1"
    if [ -n "${LIW_TEST_CACHE:-}" ] && [ -d "$LIW_TEST_CACHE" ]; then
      cp "$2" "$LIW_TEST_CACHE/$2" 2>/dev/null || true
    fi
  fi
}

# # We need to have scikit-image for some of our tests, and if there aren't
# # wheels published for it, we need to have the tools to build it locally.
# if python3 -c 'import sys;sys.exit(not (sys.version_info >= (3, 11)))'; then
#   apt-get update
#   apt-get install -y gcc build-essential
# fi

python3 -m venv venv
if [ -d venv/Scripts ]; then
  # A Windows venv (this script runs under PortableGit's bash there): the
  # activate script of python < 3.12 leaves a C:\ path in PATH, which msys
  # bash cannot split, so activate by hand.
  export VIRTUAL_ENV="$(pwd)/venv"
  export PATH="$VIRTUAL_ENV/Scripts:$PATH"
else
  . venv/bin/activate
fi

python --version
# (python -m pip: on Windows, pip.exe cannot replace itself)
python -m pip install --upgrade pip
pip install --upgrade setuptools
pip uninstall -y numpy scipy
pip cache purge || true

echo 'Test installing pyvips and other dependencies from wheels via large_image'
if $TEST_BIOFORMATS && $TEST_JAVABRIDGE; then pip install 'large-image[bioformats]' -f "$WHEELHOUSE"; fi
if $TEST_GDAL; then pip install --no-index -f "$WHEELHOUSE" gdal; pip install 'large-image[gdal]' -f "$WHEELHOUSE"; fi
if $TEST_GLYMUR; then pip install 'large-image[openjpeg]' -f "$WHEELHOUSE"; fi
if $TEST_MAPNIK; then pip install 'large-image[mapnik]' -f "$WHEELHOUSE"; fi
if $TEST_OPENSLIDE; then pip install 'large-image[openslide]' -f "$WHEELHOUSE"; fi
# (pylibmc by name: large-image's memcached extra leaves it out on Windows)
if $TEST_PYLIBMC; then pip install --no-index -f "$WHEELHOUSE" pylibmc; pip install 'large-image[memcached]' -f "$WHEELHOUSE"; fi
if $TEST_PYLIBTIFF; then pip install 'large-image[tiff]' -f "$WHEELHOUSE"; fi
if $TEST_PYVIPS; then pip install 'large-image[vips]' -f "$WHEELHOUSE"; fi
if $TEST_GDAL && $TEST_PYVIPS; then pip install 'large-image[converter]' -f "$WHEELHOUSE"; fi

echo 'Test that no library needs the thread-local storage of another library to be static'
# A shared library that uses the initial-exec model to reach a thread-local
# variable defined in a different library requires that other library's
# thread-local storage to be in the static TLS block.  If the other library
# was already loaded and its storage is in use as dynamic, the load fails
# with "cannot allocate memory in static TLS block", so whether an import
# works depends on what was imported before it.  This reads the installed
# files and does not depend on import order.  Only ELF files are examined,
# so it finds nothing to check on macos and Windows.
python - "$WHEELHOUSE" <<'EOF'
import importlib.metadata
import os
import re
import struct
import sys

# e_machine: relocation type of an initial-exec TLS access
IE_RELOCS = {
    62: 18,  # x86_64: R_X86_64_TPOFF64
    183: 1030,  # aarch64: R_AARCH64_TLS_TPREL
}


def check(path):
    """
    Check one file.

    :param path: the file to check.
    :returns: None if this is not a shared library we can check, otherwise a
        tuple of (the size of the library's own TLS block if it reaches it
        with the initial-exec model, else 0; a sorted list of TLS symbols
        from other libraries that it reaches with the initial-exec model).
    """
    with open(path, 'rb') as fptr:
        data = fptr.read()
    if data[:6] != b'\x7fELF\x02\x01':
        return None
    machine = struct.unpack_from('<H', data, 18)[0]
    if machine not in IE_RELOCS:
        return None
    phoff = struct.unpack_from('<Q', data, 32)[0]
    phentsize, phnum = struct.unpack_from('<HH', data, 54)
    loads = []
    dynamic = None
    tlssize = 0
    for idx in range(phnum):
        ptype, _, offset, vaddr, _, filesz, memsz, align = struct.unpack_from(
            '<IIQQQQQQ', data, phoff + idx * phentsize)
        if ptype == 1:  # PT_LOAD
            loads.append((vaddr, offset, filesz))
        elif ptype == 2:  # PT_DYNAMIC
            dynamic = (offset, filesz)
        elif ptype == 3:  # PT_INTERP: a program, not a library
            return None
        elif ptype == 7:  # PT_TLS
            align = max(align, 1)
            tlssize = (memsz + align - 1) // align * align
    if dynamic is None:
        return None

    def fileoffset(addr):
        for vaddr, offset, filesz in loads:
            if vaddr <= addr < vaddr + filesz:
                return offset + addr - vaddr
        return None

    tags = {}
    for pos in range(dynamic[0], dynamic[0] + dynamic[1], 16):
        tag, value = struct.unpack_from('<qQ', data, pos)
        if not tag:
            break
        tags.setdefault(tag, value)
    symtab = fileoffset(tags.get(6, 0))  # DT_SYMTAB
    strtab = fileoffset(tags.get(5, 0))  # DT_STRTAB
    own = False
    external = set()
    # DT_RELA and DT_RELASZ, DT_JMPREL and DT_PLTRELSZ
    for addrtag, sizetag in ((7, 8), (23, 2)):
        start = fileoffset(tags.get(addrtag, 0))
        if start is None or sizetag not in tags:
            continue
        for pos in range(start, start + tags[sizetag], 24):
            info = struct.unpack_from('<Q', data, pos + 8)[0]
            if info & 0xffffffff != IE_RELOCS[machine]:
                continue
            symidx = info >> 32
            if not symidx or symtab is None or strtab is None:
                own = True
                continue
            nameidx, _, _, shndx = struct.unpack_from(
                '<IBBH', data, symtab + symidx * 24)
            if shndx:  # defined in this file
                own = True
                continue
            name = data[strtab + nameidx:data.index(b'\0', strtab + nameidx)]
            external.add(name.decode(errors='replace'))
    return tlssize if own else 0, sorted(external)


def normalize(name):
    return re.sub(r'[-_.]+', '-', name).lower()


if __name__ == '__main__':
    wheelhouse = sys.argv[1]
    ours = set()
    if os.path.isdir(wheelhouse):
        ours = {normalize(name.split('-')[0])
                for name in os.listdir(wheelhouse) if name.endswith('.whl')}
    checked = 0
    failed = 0
    seen = set()
    for dist in importlib.metadata.distributions():
        distname = normalize(dist.metadata['Name'] or '')
        for entry in dist.files or []:
            path = os.path.realpath(str(dist.locate_file(entry)))
            if path in seen or not os.path.isfile(path):
                continue
            seen.add(path)
            try:
                result = check(path)
            except Exception as exc:
                print('Could not check %s: %r' % (path, exc))
                continue
            if result is None:
                continue
            checked += 1
            tlssize, external = result
            label = '%s: %s' % (distname, entry)
            if tlssize:
                print('note: %s uses %d bytes of static TLS for its own '
                      'variables' % (label, tlssize))
            if external and distname in ours:
                failed += 1
                print('FAIL: %s needs static TLS for variables of another '
                      'library: %s' % (label, ', '.join(external)))
            elif external:
                print('note (not one of our wheels): %s needs static TLS for '
                      'variables of another library: %s' % (
                          label, ', '.join(external)))
    print('Checked %d shared libraries; %d failed' % (checked, failed))
    sys.exit(1 if failed else 0)
EOF

if $TEST_OPENSLIDE; then
  echo 'Test basic import of openslide'
  python -c 'import openslide'
fi
if $TEST_GDAL; then
  echo 'Test basic import of gdal'
  python -c 'from osgeo import gdal'
fi
if $TEST_MAPNIK; then
  echo 'Test basic import of mapnik'
  python -c 'import mapnik'
fi
if $TEST_PYVIPS; then
  echo 'Test basic import of pyvips'
  python -c 'import pyvips'
fi
if $TEST_BIOFORMATS && $TEST_JAVABRIDGE; then
  echo 'Test basic import of javabridge'
  python -c 'import javabridge'
fi
if $TEST_PYLIBMC; then
  echo 'Test basic import of pylibmc'
  python -c 'import pylibmc'
fi
if $TEST_PYLIBTIFF; then
  echo 'Test basic import of libtiff'
  python -c 'import libtiff'
fi
if $TEST_GLYMUR; then
  echo 'Test basic import of glymur'
  python -c 'import glymur'
fi
if $TEST_BIOFORMATS && $TEST_GDAL && $TEST_GLYMUR && $TEST_JAVABRIDGE && $TEST_MAPNIK && $TEST_OPENSLIDE && $TEST_PYLIBMC && $TEST_PYLIBTIFF && $TEST_PYVIPS; then
  echo 'Test basic imports of all wheels'
  python -c 'import libtiff, openslide, pyvips, osgeo, mapnik, glymur, javabridge'
fi
if $TEST_GDAL; then
  echo 'Time import of gdal'
  python -c 'import sys,time;s = time.time();from osgeo import gdal;sys.exit(0 if time.time()-s < 1 else ("Slow GDAL import %5.3fs" % (time.time() - s)))'
fi

if $TEST_MAPNIK; then
  echo 'Test import of pyproj after mapnik'
  python <<EOF
import mapnik
import pyproj
print(pyproj.Proj('+init=epsg:4326 +type=crs'))
EOF
fi

echo 'Download an openslide file'
dl https://data.kitware.com/api/v1/file/5be43d9c8d777f217991e1c2/download sample.svs
echo 'Download a tiff file'
dl https://data.kitware.com/api/v1/file/5be43e398d777f217991e21f/download sample.tif
echo 'Download another tiff file'
dl https://data.kitware.com/api/v1/file/57b345d28d777f126827dc26/download sample.ptif
echo 'Download a tiff file that requires a newer openjpeg'
dl https://data.kitware.com/api/v1/file/5be348568d777f21798fa1d1/download sample_jp2.tif
echo 'Download a png file'
dl https://github.com/girder/large_image/raw/master/test/test_files/yb10kx5ktrans.png yb10kx5ktrans.png
echo 'Download a geotiff file'
dl https://data.kitware.com/api/v1/file/5be43e848d777f217991e270/download landcover.tif
echo 'Download a somewhat bad nitf file'
dl https://data.kitware.com/api/v1/file/5cee913e8d777f072bf1c47a/download sample.ntf
echo 'Download an rgba geotiff'
dl https://data.kitware.com/api/v1/file/6862d7564263e86bc81ba30d/download rgba_geotiff.tiff
echo 'Download a czi file'
dl https://data.kitware.com/api/v1/file/5f048d599014a6d84e005dfc/download sample.czi
echo 'Download an scn file'
dl https://data.kitware.com/api/v1/file/5cb8ba728d777f072b4b2663/download leica.scn
echo 'Download an ome.tiff file'
dl https://data.kitware.com/api/v1/file/5cb9c6288d777f072b4e85f0/download sample.ome.tif
echo 'Download a webp compressed file'
dl https://data.kitware.com/api/v1/file/hashsum/sha512/8b640e9adcd0b8aba794666027b80215964d075e76ca2ebebefc7e17c3cd79af7da40a40151e2a2ba0ae48969e54275cf69a3cfc1a2a6b87fbb0d186013e5489/download d042-353.crop.small.float32.tif
echo 'Download a MIRAX (mrxs) file'
dl https://data.kitware.com/api/v1/file/hashsum/sha512/c5195f2740e92e4375c5011c4dd34d9b3e8524166ba1478ead95ad1a9207b10f3a27488ee3c7f55c6ff3b9412618d48f5dfd0a45e4f776b30c872b9ed1ab30d3/download mrxs.zip
echo 'Download a jp2 file'
dl https://github.com/OSGeo/gdal/raw/master/autotest/gdrivers/data/jpeg2000/erdas_foo.jp2 erdas_foo.jp2

if $TEST_OPENSLIDE; then
  echo 'Use large_image to read an openslide file'
  python <<EOF
import large_image, pprint
ts = large_image.getTileSource('sample.svs')
pprint.pprint(ts.getMetadata())
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000),
                      scale=dict(magnification=20), tile_position=1000)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
fi
if $TEST_PYLIBTIFF; then
  echo 'Use large_image to read a tiff, then another tiff file'
  python <<EOF
import large_image, pprint
ts = large_image.getTileSource('sample.tif')
pprint.pprint(ts.getMetadata())
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000),
                      scale=dict(magnification=20), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())

ts = large_image.getTileSource('sample.ptif')
pprint.pprint(ts.metadata)
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000),
                      scale=dict(magnification=20), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
fi

if $TEST_PYVIPS; then
  echo 'Check that pyvips has the Image.dzsave method'
  python <<EOF
import pyvips
print(pyvips.Image.black(10,10).dzsave)
EOF
fi

if $TEST_PYVIPS; then
  echo 'Use large_image to read a tiff file that requires a newer openjpeg'
  python <<EOF
import pyvips
pyvips.Image.new_from_file('sample_jp2.tif').write_to_file(
  'sample_jp2_out.tif', compression='jpeg', Q=90, tile=True,
  tile_width=256, tile_height=256, pyramid=True, bigtiff=True)
import large_image, pprint
ts = large_image.getTileSource('sample_jp2_out.tif')
pprint.pprint(ts.getMetadata())
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
  echo 'Open a png with pyvips'
  python <<EOF
import pyvips
pyvips.Image.new_from_file('yb10kx5ktrans.png')
EOF
fi
if $TEST_GDAL; then
  echo 'Use gdal to open a geotiff file'
  python <<EOF
from osgeo import gdal
gdal.UseExceptions()
import pprint
d = gdal.Open('landcover.tif')
pprint.pprint({
  'RasterXSize': d.RasterXSize,
  'RasterYSize': d.RasterYSize,
  'GetProjection': d.GetProjection(),
  'GetGeoTransform': d.GetGeoTransform(),
  'RasterCount': d.RasterCount,
  'band.GetStatistics': d.GetRasterBand(1).GetStatistics(True, True),
  'band.GetNoDataValue': d.GetRasterBand(1).GetNoDataValue(),
  'band.GetScale': d.GetRasterBand(1).GetScale(),
  'band.GetOffset': d.GetRasterBand(1).GetOffset(),
  'band.GetUnitType': d.GetRasterBand(1).GetUnitType(),
  'band.GetCategoryNames': d.GetRasterBand(1).GetCategoryNames(),
  'band.GetColorInterpretation': d.GetRasterBand(1).GetColorInterpretation(),
  'band.GetColorTable().GetCount': d.GetRasterBand(1).GetColorTable().GetCount(),
  'band.GetColorTable().GetColorEntry(0)': d.GetRasterBand(1).GetColorTable().GetColorEntry(0),
  'band.GetColorTable().GetColorEntry(1)': d.GetRasterBand(1).GetColorTable().GetColorEntry(1),
})
EOF
fi
if $TEST_GDAL || $TEST_MAPNIK || $TEST_PYVIPS; then
echo 'Use large_image to read a geotiff file'
python <<EOF
import large_image, pprint
ts = large_image.getTileSource('landcover.tif')
pprint.pprint({k: v if k != 'bands' else '<trimmed>' for k, v in ts.getMetadata().items()})
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=200)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
if $TEST_GDAL; then
  echo 'Use large_image to read a geotiff file with a projection'
python <<EOF
import large_image, pprint
ts = large_image.getTileSource('landcover.tif', projection='EPSG:3857')
pprint.pprint({k: v if k != 'bands' else '<trimmed>' for k, v in ts.getMetadata().items()})
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
tile = ts.getTile(1178, 1507, 12)
pprint.pprint(repr(tile[1400:1440]))
EOF
fi
fi
if $TEST_GDAL; then
  echo 'Use large_image to read a geotiff file with a projection via gdal'
  python <<EOF
import large_image_source_gdal, pprint
ts = large_image_source_gdal.GDALFileTileSource('landcover.tif', projection='EPSG:3857')
pprint.pprint({k: v if k != 'bands' else '<trimmed>' for k, v in ts.getMetadata().items()})
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
tile = ts.getTile(1178, 1507, 12)
pprint.pprint(repr(tile[1400:1440]))
EOF
fi
if $TEST_MAPNIK; then
  echo 'Use large_image to read a geotiff file with a projection via mapnik'
  python <<EOF
import large_image_source_mapnik, pprint
ts = large_image_source_mapnik.MapnikFileTileSource('landcover.tif', projection='EPSG:3857')
pprint.pprint({k: v if k != 'bands' else '<trimmed>' for k, v in ts.getMetadata().items()})
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
tile = ts.getTile(1178, 1507, 12)
pprint.pprint(repr(tile[1400:1440]))
EOF
  echo 'Use large_image to read a geotiff file with a projection and style via mapnik'
  python <<EOF
import large_image_source_mapnik, pprint
ts = large_image_source_mapnik.MapnikFileTileSource('landcover.tif', projection='EPSG:3857', style={'band': 1, 'min': 0, 'max': 100,
                    'scheme': 'discrete',
                    'palette': 'matplotlib.Plasma_6'})
pprint.pprint({k: v if k != 'bands' else '<trimmed>' for k, v in ts.getMetadata().items()})
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
tile = ts.getTile(1178, 1507, 12)
pprint.pprint(repr(tile[1400:1440]))
EOF
fi
if $TEST_OPENSLIDE && $TEST_PYVIPS; then
  echo 'Test that pyvips and openslide can both be imported, pyvips first'
  python <<EOF
import pyvips, openslide
pyvips.Image.new_from_file('sample_jp2.tif').write_to_file(
  'sample_jp2_out.tif', compression='jpeg', Q=90, tile=True,
  tile_width=256, tile_height=256, pyramid=True, bigtiff=True)
EOF
  echo 'Test that pyvips and openslide can both be imported, openslide first'
  python <<EOF
import openslide, pyvips
pyvips.Image.new_from_file('sample_jp2.tif').write_to_file(
  'sample_jp2_out.tif', compression='jpeg', Q=90, tile=True,
  tile_width=256, tile_height=256, pyramid=True, bigtiff=True)
EOF
fi
if $TEST_MAPNIK && $TEST_PYVIPS; then
  echo 'Test that pyvips and mapnik can both be imported, pyvips first'
  python <<EOF
import pyvips, mapnik
pyvips.Image.new_from_file('sample_jp2.tif').write_to_file(
  'sample_jp2_out.tif', compression='jpeg', Q=90, tile=True,
  tile_width=256, tile_height=256, pyramid=True, bigtiff=True)
EOF
  echo 'Test that pyvips and mapnik can both be imported, mapnik first'
  python <<EOF
import mapnik, pyvips
pyvips.Image.new_from_file('sample_jp2.tif').write_to_file(
  'sample_jp2_out.tif', compression='jpeg', Q=90, tile=True,
  tile_width=256, tile_height=256, pyramid=True, bigtiff=True)
EOF
fi
if $TEST_GDAL; then
  echo 'Use gdal to open a nitf file'
  python <<EOF
from osgeo import gdal
gdal.UseExceptions()
import pprint
d = gdal.Open('sample.ntf')
pprint.pprint({
  'RasterXSize': d.RasterXSize,
  'RasterYSize': d.RasterYSize,
  'GetProjection': d.GetProjection(),
  'GetGeoTransform': d.GetGeoTransform(),
  'RasterCount': d.RasterCount,
  })
pprint.pprint(d.GetMetadata()['NITF_BLOCKA_FRFC_LOC_01'])
EOF
fi

if $TEST_GDAL; then
  echo 'Use large_image and gdal to open an rgba geotiff'
python <<EOF
import large_image
print(large_image.open('rgba_geotiff.tiff'))
EOF
fi

if $TEST_GDAL && $TEST_MAPNIK; then
  echo 'Use large_image and gdal to open a jp2 after importing mapnik'
python <<EOF
import large_image_source_mapnik
import large_image_source_gdal
ts = large_image_source_gdal.open('erdas_foo.jp2')
print(repr(ts.getThumbnail()))
EOF
fi

if $TEST_MAPNIK; then
  echo 'Test import order with shapely, mapnik, and pyproj'
  if pip install shapely; then (
    python -c 'import shapely;import mapnik;import pyproj;print(pyproj.Proj("epsg:4326"))'
    python -c 'import pyproj;import shapely;import mapnik;print(pyproj.Proj("epsg:4326"))'
    python -c 'import mapnik;import pyproj;import shapely;print(pyproj.Proj("epsg:4326"))'
    python -c 'import shapely;import pyproj;import mapnik;print(pyproj.Proj("epsg:4326"))'
    python -c 'import mapnik;import shapely;import pyproj;print(pyproj.Proj("epsg:4326"))'
    python -c 'import pyproj;import mapnik;import shapely;print(pyproj.Proj("epsg:4326"))'
  ); else echo 'no shapely available'; fi
fi
echo 'Test running executables'
if $TEST_PYLIBTIFF; then
  `python -c 'import os,sys,libtiff;sys.stdout.write(os.path.dirname(libtiff.__file__))'`/bin/tiffinfo landcover.tif
  tiffinfo landcover.tif
fi
if $TEST_GLYMUR; then
  `python -c 'import os,sys,glymur;sys.stdout.write(os.path.dirname(glymur.__file__))'`/bin/opj_dump -h | grep -q 'opj_dump utility from the OpenJPEG project'
  opj_dump -h | grep -q 'opj_dump utility from the OpenJPEG project'
fi
if $TEST_OPENSLIDE; then
  if slidetool --version; then
    `python -c 'import os,sys,openslide;sys.stdout.write(os.path.dirname(openslide.__file__))'`/bin/slidetool --version
    slidetool --version
  else
    `python -c 'import os,sys,openslide;sys.stdout.write(os.path.dirname(openslide.__file__))'`/bin/openslide-show-properties --version
    openslide-show-properties --version
  fi
fi

if $TEST_GDAL; then
  `python -c 'import os,sys,osgeo;sys.stdout.write(os.path.dirname(osgeo.__file__))'`/bin/gdalinfo --version
  gdalinfo --version
  gdalinfo --formats
  # wc yielded "159 1055 8030" on 2021-11-12
  gdalinfo --formats | wc
  gdal-config --formats
  # wc yielded "1 104 605" on 2021-11-12
  gdal-config --formats | wc
  python <<EOF
import os
import platform
known = set('JPEG raw GTIFF MEM vrt Derived GTI LIBERTIFF HFA NITF GXF AAIGrid CEOS SAR_CEOS DTED JDEM Envisat L1B RS2 ILWIS RMF Leveller SRTMHGT IDRISI GSG ERS PALSARJaxa DIMAP GFF COSAR PDS ADRG COASP TSX Terragen MSGN TIL northwood SAGA XYZ AVIF HEIF ESRIC HF2 KMLSUPEROVERLAY CTG ZMap NGSGEOID IRIS MAP CALS SAFE SENTINEL2 PRF MRF WMTS GRIB BMP TGA STACTA SNAP_TIFF BSB AIGrid USGSDEM AirSAR PCIDSK SIGDEM MSG RIK STACIT PDF RCM GDALG PNG GIF WCS HTTP netCDF Zarr DAAS EEDA FITS HDF5 PLMOSAIC WMS OGCAPI GTA WEBP HDF4 MBTiles PostGISRaster KEA JP2OpenJPEG EXR PCRaster JPEGXL MiraMon MrSID GeoJSON TAB Shape KML VRT AVC GML CSV DGN GMT S57 GeoRSS DXF PGDump GPSBabel EDIGEO SXF OpenFileGDB WAsP Selafin JML VDV FlatGeobuf MapML ADBC MiraMon AIVector JSONFG GPX GMLAS CSW NAS PLSCENES SOSI WFS OAPIF NGW Elastic XODR Idrisi PDS SQLite GeoPackage OSM VFK MVT PMTiles AmigoCloud Carto ILI MySQL PG XLSX XLS CAD GTFS ODS LVBAG'.lower().split())
if platform.machine() in ('aarch64', 'arm64'):
    known -= {'mrsid', }
current = set(os.popen('gdal-config --formats').read().lower().split())
print('New formats: %s' % ' '.join(sorted(current - known)))
print('Missing formats: %s' % ' '.join(sorted(known - current)))
if len(known-current):
    raise Exception('Missing previously known format')
EOF
  # Fail if we end up with fewer formats in GDAL than we once had.
  if (( $(gdal-config --formats | wc -w) < 98 )); then false; fi
fi
if $TEST_GDAL; then
  echo 'Check that gdal can read 7z and rar archives (libarchive)'
  python <<EOF
from osgeo import gdal
prefixes = gdal.GetFileSystemsPrefixes()
missing = [p for p in ('/vsi7z/', '/vsirar/') if p not in prefixes]
if missing:
    raise Exception('gdal was built without libarchive: no %s' % ' '.join(missing))
EOF
fi
if $TEST_GDAL; then
  echo 'Check that netCDF-4 zstd, bzip2, blosc, and szip compression work (HDF5 filters)'
  python <<EOF
import struct
from osgeo import gdal
gdal.UseExceptions()
values = struct.pack('<64i', *range(64))
# HDF5 filter ids and parameters, as nc_def_var_zstd/bzip2/blosc/szip pass
# them.  szip is built into hdf5 (libaec); the others are plugins.
filters = {'zstd': '32015,3', 'bzip2': '307,9', 'blosc': '32001,0,0,0,0,5,1,1',
           'szip': '4,32,32'}
failed = []
for name, spec in filters.items():
    path = 'filter_%s.nc' % name
    try:
        ds = gdal.GetDriverByName('netCDF').CreateMultiDimensional(path)
        rg = ds.GetRootGroup()
        dim = rg.CreateDimension('x', None, None, 64)
        arr = rg.CreateMDArray(
            'v', [dim], gdal.ExtendedDataType.Create(gdal.GDT_Int32),
            ['FILTER=' + spec])
        arr.Write(values)
        ds = rg = dim = arr = None
        ds = gdal.OpenEx(path, gdal.OF_MULTIDIM_RASTER)
        if ds.GetRootGroup().OpenMDArray('v').Read() != values:
            raise Exception('data read back differs')
        ds = None
    except Exception as exc:
        failed.append('%s (%s)' % (name, exc))
if failed:
    raise Exception('netCDF-4 HDF5 filters are missing: %s' % '; '.join(failed))
EOF
fi
if $TEST_GDAL; then
  echo 'Check that gdal can read and write vector formats (GeoJSON, GeoPackage, Shapefile)'
  python <<EOF
import json
from osgeo import gdal, ogr
gdal.UseExceptions()
geojson = {'type': 'FeatureCollection', 'features': [
    {'type': 'Feature', 'properties': {'name': 'a'},
     'geometry': {'type': 'Point', 'coordinates': [-73.5, 42.5]}},
    {'type': 'Feature', 'properties': {'name': 'b'},
     'geometry': {'type': 'Point', 'coordinates': [-72.5, 43.5]}}]}
with open('vector.geojson', 'w') as fptr:
    json.dump(geojson, fptr)
ds = gdal.OpenEx('vector.geojson', gdal.OF_VECTOR)
layer = ds.GetLayer(0)
if ds.GetDriver().ShortName != 'GeoJSON' or layer.GetFeatureCount() != 2:
    raise Exception('gdal did not read the GeoJSON vector file')
feature = layer.GetNextFeature()
if feature.GetField('name') != 'a' or feature.GetGeometryRef().GetX() != -73.5:
    raise Exception('GeoJSON feature read back wrong')
failed = []
# Round trip through drivers that need extra libraries (GeoPackage uses
# sqlite) or that are commonly used (Shapefile).
for driver, dest in (('GPKG', 'vector.gpkg'), ('ESRI Shapefile', 'vector.shp')):
    try:
        out = gdal.VectorTranslate(dest, ds, format=driver)
        out = None
        check = gdal.OpenEx(dest, gdal.OF_VECTOR)
        if check.GetDriver().ShortName != driver:
            raise Exception('opened with %s' % check.GetDriver().ShortName)
        chk = check.GetLayer(0)
        if chk.GetFeatureCount() != 2:
            raise Exception('feature count %d' % chk.GetFeatureCount())
        names = sorted(f.GetField('name') for f in chk)
        if names != ['a', 'b']:
            raise Exception('fields read back as %r' % names)
        check = chk = None
    except Exception as exc:
        failed.append('%s (%s)' % (driver, exc))
ds = layer = feature = None
if failed:
    raise Exception('vector round trip failed: %s' % '; '.join(failed))
EOF
fi
if $TEST_MAPNIK; then
  echo 'Check that mapnik bundles the HDF5 filter plugins'
  python <<EOF
import os
import mapnik
path = os.path.join(os.path.dirname(os.path.abspath(mapnik.__file__)), 'hdf5plugin')
if (not os.path.isdir(path) or
        not any('h5zstd' in name for name in os.listdir(path)) or
        path not in os.environ.get('HDF5_PLUGIN_PATH', '').split(os.pathsep)):
    raise Exception('mapnik does not bundle the HDF5 filter plugins')
EOF
fi
if $TEST_PYLIBTIFF; then
  echo 'Check that libtiff has LERC compression'
  python <<EOF
from libtiff import libtiff_ctypes
COMPRESSION_LERC = 34887
if not libtiff_ctypes.libtiff.TIFFIsCODECConfigured(COMPRESSION_LERC):
    raise Exception('libtiff was built without LERC compression (liblerc)')
EOF
fi
if $TEST_PYVIPS; then
  echo 'Check that the bundled ImageMagick has its coders'
  magick="$(python -c 'import os,sys,pyvips;sys.stdout.write(os.path.dirname(pyvips.__file__))')/bin/magick"
  "$magick" -size 8x8 xc:red magick_check.bmp
  "$magick" identify magick_check.bmp
  echo 'Check that the magick console script uses the bundled configuration files'
  magick -list delegate | tee magick_delegate.txt
  grep -q 'pyvips.etc.ImageMagick.delegates\.xml' magick_delegate.txt
  magick -size 8x8 xc:red magick_check.png 2>&1 | tee magick_check.txt
  if grep -q UnableToOpenConfigureFile magick_check.txt; then
    echo 'the bundled magick did not find its configuration files'
    false
  fi
  echo 'Check that libvips can load a format only ImageMagick reads'
  python <<EOF
import pyvips
# libvips has no BMP loader of its own; it reads BMP through ImageMagick.
image = pyvips.Image.new_from_file('magick_check.bmp')
print(image.width, image.height, image.get('vips-loader'))
if not image.get('vips-loader').startswith('magickload') or image.avg() == 0:
    raise Exception('libvips did not read the BMP through ImageMagick')
EOF
fi
if $TEST_MAPNIK; then
  `python -c 'import os,sys,mapnik;sys.stdout.write(os.path.dirname(mapnik.__file__))'`/bin/mapnik-render --version 2>&1 | grep version
  mapnik-render --version 2>&1 | grep version
fi
if $TEST_PYVIPS; then
  `python -c 'import os,sys,pyvips;sys.stdout.write(os.path.dirname(pyvips.__file__))'`/bin/vips --version
  vips --version
fi
if $TEST_GDAL; then
  echo 'test GDAL transform'
  python <<EOF
from osgeo import ogr, osr
import sys
poly = ogr.CreateGeometryFromWkt('POLYGON ((1319547.040429464 2658548.125730889, 2005547.040429464 2658548.125730889, 2005547.040429464 2148548.125730889, 1319547.040429464 2148548.125730889, 1319547.040429464 2658548.125730889))')
source = osr.SpatialReference()
source.ImportFromWkt('PROJCS["Albers Conical Equal Area",GEOGCS["NAD83",DATUM["North_American_Datum_1983",SPHEROID["GRS 1980",6378137,298.2572221010042,AUTHORITY["EPSG","7019"]],TOWGS84[0,0,0,0,0,0,0],AUTHORITY["EPSG","6269"]],PRIMEM["Greenwich",0],UNIT["degree",0.0174532925199433],AUTHORITY["EPSG","4269"]],PROJECTION["Albers_Conic_Equal_Area"],PARAMETER["standard_parallel_1",29.5],PARAMETER["standard_parallel_2",45.5],PARAMETER["latitude_of_center",23],PARAMETER["longitude_of_center",-96],PARAMETER["false_easting",0],PARAMETER["false_northing",0],UNIT["metre",1,AUTHORITY["EPSG","9001"]]]')
target = osr.SpatialReference()
target.ImportFromEPSG(4326)
transform = osr.CoordinateTransformation(source, target)
s = poly.ExportToWkt()
print(s)
poly.Transform(transform)
d = poly.ExportToWkt()
print(d)
sys.exit(s == d)
EOF
fi

if $TEST_BIOFORMATS && $TEST_JAVABRIDGE; then
  echo 'test javabridge'
  java -version
  python -c 'import javabridge, bioformats;javabridge.start_vm(class_path=bioformats.JARS, run_headless=True);javabridge.kill_vm()'

  echo 'Check bioformats version'
  python -c 'import large_image_source_bioformats;print(large_image_source_bioformats._getBioformatsVersion())'
fi

# The czi file is read through openslide, bioformats, or vips.
if { $TEST_OPENSLIDE || $TEST_PYVIPS || { $TEST_BIOFORMATS && $TEST_JAVABRIDGE; }; } && [ "$(arch)" != "aarch64" ] && [ "$(arch)" != "arm64" ]; then
  echo 'Use large_image to read a czi file'
  python <<EOF
import large_image, pprint
ts = large_image.getTileSource('sample.czi')
pprint.pprint(ts.getMetadata())
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000),
                      scale=dict(magnification=20), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
fi

if $TEST_BIOFORMATS && $TEST_JAVABRIDGE; then
  echo 'test javabridge with different encoding'
  java -version
  python -c 'import javabridge, bioformats;javabridge.start_vm(class_path=bioformats.JARS, run_headless=True);javabridge.kill_vm()'
  python <<EOF
import large_image_source_bioformats, pprint
ts = large_image_source_bioformats.open('sample.svs')
pprint.pprint(ts.getMetadata())
ti = ts.getSingleTile(tile_size=dict(width=1000, height=1000),
                      scale=dict(magnification=20), tile_position=100)
pprint.pprint(ti)
print(ti['tile'].size)
pprint.pprint(ti['tile'][:4,:4].tolist())
EOF
fi

if $TEST_GDAL; then
  echo 'test with Django gis'
  pip install django
  python <<EOF
import sys, osgeo, django.conf
django.conf.settings.configure()
django.conf.settings.GDAL_LIBRARY_PATH=osgeo.GDAL_LIBRARY_PATH
django.conf.settings.GEOS_LIBRARY_PATH=osgeo.GEOS_LIBRARY_PATH
from django.contrib.gis.gdal import CoordTransform, SpatialReference
from django.contrib.gis.geos import Polygon
spatial_ref = SpatialReference('PROJCS["Albers Conical Equal Area",GEOGCS["NAD83",DATUM["North_American_Datum_1983",SPHEROID["GRS 1980",6378137,298.2572221010042,AUTHORITY["EPSG","7019"]],TOWGS84[0,0,0,0,0,0,0],AUTHORITY["EPSG","6269"]],PRIMEM["Greenwich",0],UNIT["degree",0.0174532925199433],AUTHORITY["EPSG","4269"]],PROJECTION["Albers_Conic_Equal_Area"],PARAMETER["standard_parallel_1",29.5],PARAMETER["standard_parallel_2",45.5],PARAMETER["latitude_of_center",23],PARAMETER["longitude_of_center",-96],PARAMETER["false_easting",0],PARAMETER["false_northing",0],UNIT["metre",1,AUTHORITY["EPSG","9001"]],AUTHORITY["EPSG","4269"]]')
trans = CoordTransform(spatial_ref, SpatialReference(spatial_ref.srid))
poly = Polygon([[1319547.040429464, 2658548.125730889], [2005547.040429464, 2658548.125730889], [2005547.040429464, 2148548.125730889], [1319547.040429464, 2148548.125730889], [1319547.040429464, 2658548.125730889]])
# These will be different if everything is correct
print(poly)
poly2 = poly.transform(trans, clone=True)
print(poly2)
sys.exit(str(poly)[10:]==str(poly2)[10:])
EOF
fi

if $TEST_OPENSLIDE && $TEST_PYVIPS; then
  echo 'test openslide and pyvips rejecting a fluorescent leica image'
  # Ideally we would eventually support these here
  python <<EOF
import openslide
import pyvips

try:
  openslide.OpenSlide('leica.scn')
  raise Exception('Surprise success')
except openslide.lowlevel.OpenSlideError:
  pass

try:
  pyvips.Image.new_from_file('leica.scn')
  raise Exception('Surprise success')
except pyvips.error.Error:
  pass
EOF
fi

echo 'test an ome.tiff file'
if $TEST_PYVIPS; then
  python <<EOF
import large_image_source_vips

large_image_source_vips.open('sample.ome.tif')
EOF
fi

echo 'test a flattened mrxs file'
if $TEST_OPENSLIDE; then
  mkdir mrxs
  python <<EOF
import os
import zipfile

import large_image_source_openslide

with zipfile.ZipFile('mrxs.zip') as z:
    [open(os.path.join('mrxs', os.path.basename(f)), 'wb').write(z.read(f)) for f in z.namelist() if not f.endswith('/')]
ts = large_image_source_openslide.open('mrxs/Mirax2-Fluorescence-1.mrxs')
assert ts.sizeX == 10487
assert ts.sizeY == 13350
EOF
fi

if $TEST_PYVIPS; then
  echo 'test vips conversion'
  vips tiffsave sample.ome.tif sample.lzw.tif --tile --tile-width 256 --tile-height 256 --pyramid --bigtiff --compression lzw --predictor horizontal
  ls -l sample.lzw.tif
  tifftools dump sample.lzw.tif,1 | grep -q 'Predictor'
  vips tiffsave sample.ome.tif sample.jpeg.tif --tile --tile-width 256 --tile-height 256 --pyramid --bigtiff --compression jpeg --Q 90
  ls -l sample.jpeg.tif
fi

if $TEST_GDAL && $TEST_PYVIPS; then
  echo 'test libvips and webp'
  python <<EOF
import os
import shutil
import tempfile

import large_image_converter.__main__ as main

tmpdir = tempfile.mkdtemp()
try:
    main.main(['d042-353.crop.small.float32.tif', os.path.join(tmpdir, 'outfloat.tiff'), '--compression', 'webp'])
finally:
    shutil.rmtree(tmpdir, ignore_errors=True)
EOF
fi

if $TEST_GDAL && $TEST_PYVIPS; then
  echo 'test libvips and jpeg'
  python <<EOF
import os
import shutil
import tempfile

import large_image_converter.__main__ as main

tmpdir = tempfile.mkdtemp()
try:
    main.main(['d042-353.crop.small.float32.tif', os.path.join(tmpdir, 'outfloatjpeg.tiff'), '--compression', 'jpeg'])
finally:
    shutil.rmtree(tmpdir, ignore_errors=True)
EOF
fi

if $TEST_GDAL; then
  echo 'test GDAL vsicurl'
  vsicurl_ok=''
  for attempt in 1 2 3; do
    if python <<EOF
import large_image_source_gdal
ts = large_image_source_gdal.open('https://data.kitware.com/api/v1/file/hashsum/sha512/5e56cdb8fb1a02615698a153862c10d5292b1ad42836a6e8bce5627e93a387dc0d3c9b6cfbd539796500bc2d3e23eafd07550f8c214e9348880bbbc6b3b0ea0c/download')
print(ts.getMetadata())
EOF
    then
      vsicurl_ok=1
      break
    fi
    echo "vsicurl attempt $attempt failed; retrying"
    sleep 10
  done
  [ -n "$vsicurl_ok" ] || exit 1
fi

# if $TEST_PYVIPS; then
#   echo 'test pyvips and large svg'
#   python <<EOF
# import pyvips
# svgImage = pyvips.Image.svgload_buffer('<svg viewBox="0 0 57578 56112" xmlns="http://www.w3.org/2000/svg"><path fill-rule="evenodd" fill="black" d="M 58815,54197 L 58252,54478 L 57689.,54760 L 58346,55510 L 58815,54197 z"/></svg>'.encode())
# svgImage.tiffsave("/tmp/junk.tiff", compression="lzw")
# EOF
# fi

set +eu
