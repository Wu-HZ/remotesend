"""First-install download links must agree with the signed feed contract."""
from html.parser import HTMLParser
from pathlib import Path
import unittest

from create_windows_update import ZIP_NAME
from create_android_update import APK_NAME


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.links=[]

    def handle_starttag(self,tag,attrs):
        if tag=='a':self.links.append(dict(attrs))


class DownloadPageTest(unittest.TestCase):
    def setUp(self):
        self.text=Path(__file__).with_name('windows_download_page.html').read_text(encoding='utf-8')
        self.page=Links();self.page.feed(self.text)

    def test_windows_link_is_the_same_full_zip_as_the_updater(self):
        link=next(a for a in self.page.links if a.get('id')=='windows')
        self.assertEqual(link['href'],ZIP_NAME)
        self.assertIn('完整',self.text)

    def test_android_link_uses_the_actual_signed_apk_filename(self):
        android=[a for a in self.page.links if a.get('href','').startswith('android/')]
        self.assertEqual(len(android),1)
        self.assertEqual(android[0]['href'],'android/'+APK_NAME)
        self.assertNotIn('android/app-update.apk',self.text)

    def test_fresh_download_page_does_not_require_client_or_secrets(self):
        self.assertTrue(all(not a.get('href','').startswith(('remotesend:','file:','javascript:')) for a in self.page.links))
        self.assertNotIn('RemoteSendUpdateRepair',self.text)
        self.assertNotIn('Authorization:',self.text)
        self.assertIn('credentials:\'omit\'',self.text)


if __name__=='__main__':unittest.main()
