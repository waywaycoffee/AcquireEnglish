import asyncio
from app.routers.reading_source import allowed,starter

def test_reading_proxy_only_allows_known_public_sources():
    assert allowed('https://raw.githubusercontent.com/nishkalavallabhi/OneStopEnglishCorpus/master/Texts-SeparatedByReadingLevel/Ele-Txt/Amazon-ele.txt')
    assert allowed('https://api.github.com/repos/nishkalavallabhi/OneStopEnglishCorpus/contents/Texts-SeparatedByReadingLevel/Ele-Txt')
    for url in ['http://127.0.0.1/','https://example.com/','https://raw.githubusercontent.com.evil.com/a','https://raw.githubusercontent.com/other/repo/file','https://user:pw@standardebooks.org/ebooks/a','https://standardebooks.org:broken/ebooks/a','https://api.github.com/repos/nishkalavallabhi/OneStopEnglishCorpus/contents/../../../private']:
        assert not allowed(url),url

def test_starter_readings_are_complete_original_documents():
    docs=asyncio.run(starter())['documents']
    assert len(docs)==3 and len({d['id'] for d in docs})==3
    assert all(d['plainText'] and d['segments'] and '自编' in d['sourceLabel'] for d in docs)
