import io
import json
from pathlib import Path
import tarfile
import tempfile
import unittest
import zipfile

from scripts.stage_sdk import FACADES, GROUP, PACKAGE, release_version, stage


class StageSdkTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.output = self.root / 'public'
        self.package = {'name': PACKAGE, 'version': '1.0.0-alpha.1'}
        self.version = self.package['version']
        self.tar = self.root / 'vega.tgz'
        self.pack()
        for facade in FACADES:
            name = 'engage-ads-' + facade
            path = self.root / Path(*GROUP.split('.')) / name / self.version
            path.mkdir(parents=True)
            prefix = path / (name + '-' + self.version)
            Path(f'{prefix}.pom').write_text(
                f'<project><groupId>{GROUP}</groupId><artifactId>{name}</artifactId>'
                f'<version>{self.version}</version><packaging>aar</packaging></project>')
            Path(f'{prefix}.module').write_text(json.dumps({
                'component': {'group': GROUP, 'module': name, 'version': self.version}, 'variants': []}))
            with zipfile.ZipFile(f'{prefix}.aar', 'w') as archive:
                archive.writestr('classes.jar', b'payload')
            for kind in ('sources', 'javadoc'):
                Path(f'{prefix}-{kind}.jar').write_bytes(b'payload')
            (path / 'private.txt').write_text('never include')

    def pack(self, extra=()):
        with tarfile.open(self.tar, 'w:gz') as tar:
            for name in ('README.md', 'package.json', 'auction.mjs', 'engage-tv.mjs', *extra):
                info = tarfile.TarInfo('package/' + name)
                data = json.dumps(self.package).encode() if name == 'package.json' else b'payload'
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))

    def publish(self):
        stage(self.root, self.tar, self.output, self.version, '1' * 40)

    def test_stages_only_versioned_runtime_deliverables(self):
        self.publish()
        manifest = json.loads((self.output / 'releases' / (self.version + '.json')).read_text())
        self.assertEqual(len(manifest['sha256']), 17)
        adapter = f'roku/engage-ads-roku-{self.version}.brs'
        self.assertIn(adapter, manifest['sha256'])
        self.assertIn('function EngageRokuShowBreak', (self.output / adapter).read_text())
        self.assertEqual(len(list(self.output.rglob('*.brs'))), 1)
        self.assertEqual(len(list(self.output.rglob('*.aar'))), 3)
        self.assertFalse(list(self.output.rglob('private.txt')))
        with self.assertRaises(FileExistsError):
            self.publish()

    def test_rejects_unexpected_package_files(self):
        self.pack(['.npmrc'])
        with self.assertRaises(ValueError):
            self.publish()
        self.assertFalse(self.output.exists())

    def test_requires_all_modules(self):
        next(self.root.rglob('*.aar')).unlink()
        with self.assertRaises(FileNotFoundError):
            self.publish()
        self.assertFalse(self.output.exists())

    def test_must_match_release_tag(self):
        self.assertEqual(release_version('sdk-v' + self.version, self.package), self.version)
        for tag in ('main', 'sdk-v1.0.1', 'sdk-v../1', 'sdk-v1.0.0-alpha.1/extra'):
            with self.assertRaises(ValueError):
                release_version(tag, self.package)
