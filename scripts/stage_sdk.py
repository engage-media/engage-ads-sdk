#!/usr/bin/env python3
"""Build the public Maven, npm and Roku tree. Never copy the workspace or entire staging directory."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import tarfile
import xml.etree.ElementTree as ET
import zipfile

GROUP = 'com.github.engage-media'
FACADES = ('core', 'mobile', 'tv', 'core-legacy', 'mobile-legacy', 'tv-legacy')
PACKAGE = '@engage-media/ads-vega'
ROOT = Path(__file__).resolve().parents[1]


def release_version(tag, package):
    match = re.fullmatch(r'sdk-v([0-9]+\.[0-9]+\.[0-9]+(?:-(?:alpha|beta|rc)\.[0-9]+)?)', tag)
    if not match or package['name'] != PACKAGE or package['version'] != match[1]:
        raise ValueError('Expected sdk-v<version> matching @engage-media/ads-vega')
    return match[1]


def stage(repository, tarball, destination, version, source):
    if not re.fullmatch('[a-f0-9]{40}', source):
        raise ValueError('Expected a source commit SHA')
    with tarfile.open(tarball, 'r:gz') as package:
        expected = {'package/' + name for name in ('README.md', 'package.json', 'auction.mjs', 'engage-tv.mjs')}
        members = package.getmembers()
        if (any(not m.isfile() for m in members) or len(members) != len(expected)
                or {m.name for m in members} != expected):
            raise ValueError('Unexpected Vega package contents')
        release_version('sdk-v' + version, json.load(package.extractfile('package/package.json')))

    roku = ROOT / 'roku/EngageAds.brs'
    if roku.is_symlink() or not roku.stat().st_size:
        raise ValueError('Invalid Roku source')
    files = {f'npm/engage-media-ads-vega-{version}.tgz': tarball.read_bytes(),
             f'roku/engage-ads-roku-{version}.brs': roku.read_bytes()}
    for facade in FACADES:
        name = 'engage-ads-' + facade
        folder = Path(*GROUP.split('.'), name, version)
        prefix = f'{name}-{version}'
        directory = repository / folder
        pom = ET.parse(directory / (prefix + '.pom'))
        coordinates = [pom.findtext('{*}' + field) for field in ('groupId', 'artifactId', 'version', 'packaging')]
        if coordinates != [GROUP, name, version, 'aar']:
            raise ValueError(f'Unexpected POM coordinates for {name}')
        module = json.loads((directory / (prefix + '.module')).read_bytes())
        if [module['component'][k] for k in ('group', 'module', 'version')] != coordinates[:3]:
            raise ValueError(f'Unexpected Gradle coordinates for {name}')
        for suffix in ('.aar', '.pom', '.module', '-sources.jar', '-javadoc.jar'):
            path = directory / (prefix + suffix)
            if path.is_symlink() or not path.stat().st_size:
                raise ValueError(f'Invalid artifact {path.name}')
            if suffix == '.aar':
                with zipfile.ZipFile(path) as archive:
                    if 'classes.jar' not in archive.namelist() or archive.testzip():
                        raise ValueError(f'Invalid AAR {path.name}')
            key = (Path('maven') / folder / path.name).as_posix()
            files[key] = path.read_bytes()
            for algorithm in ('sha1', 'sha256', 'sha512'):
                files[key + '.' + algorithm] = hashlib.new(algorithm, files[key]).hexdigest().encode()
        for variant in module['variants']:
            for artifact in variant.get('files', []):
                key = (Path('maven') / folder / artifact['url']).as_posix()
                if key not in files or hashlib.sha256(files[key]).hexdigest() != artifact['sha256']:
                    raise ValueError(f'Gradle payload mismatch for {key}')

    manifest = {'version': version, 'source': source,
                'sha256': {k: hashlib.sha256(v).hexdigest() for k, v in files.items()
                           if not k.endswith(('.sha1', '.sha256', '.sha512'))}}
    files[f'releases/{version}.json'] = (json.dumps(manifest, indent=2, sort_keys=True) + '\n').encode()
    if any((destination / name).exists() for name in files):
        raise FileExistsError(f'Refusing to overwrite release {version}')
    for name, data in files.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('tag')
    parser.add_argument('--source')
    parser.add_argument('--tarball', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    version = release_version(args.tag, json.loads((ROOT / 'vega/package.json').read_text()))
    if args.output:
        if not args.tarball or not args.source:
            parser.error('--output requires --tarball and --source')
        stage(ROOT / 'android/build/staging-repository', args.tarball, args.output, version, args.source)
    print(version)
