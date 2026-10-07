# Test-only deterministic exercise of the installed built-in Instagram extractor.
# No network, browser sessions, custom extractor plugin or engine source copied.
import json
from gallery_dl import config, extractor
config.clear()
config.set(('extractor', 'instagram'), 'videos', True)
config.set(('extractor', 'instagram'), 'previews', False)
e = extractor.find('https://www.instagram.com/p/fixture/')
e.initialize()
def media(pk, ext, video=False):
    value = {'pk': str(pk), 'code': 'fixture', 'media_type': 2 if video else 1,
             'taken_at': 1700000000, 'original_width': 1280, 'original_height': 720,
             'image_versions2': {'candidates': [{'url': f'https://example.invalid/photo-{pk}.{ext}', 'width': 1280, 'height': 720}]}}
    if video:
        value['video_versions'] = [{'url': f'https://example.invalid/video-{pk}.mp4', 'width': 1280, 'height': 720, 'type': 101}]
    return value
post = {'pk': 'fixture-post', 'code': 'fixture', 'taken_at': 1700000000,
        'caption': {'text': 'Offline ordered collection'}, 'user': {'pk': 'fixture-owner', 'username': 'fixture-user', 'full_name': 'Fixture'},
        'carousel_media': [media(1, 'jpg'), media(2, 'jpg', True), media(3, 'png')]}
e.login = lambda: None
e.metadata = lambda: {}
e.posts = lambda: iter([post])
print(json.dumps(list(e.items()), default=str))
