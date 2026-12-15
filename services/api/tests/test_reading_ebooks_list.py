from app.routers.reading_ebooks import include_curated_ebook


def test_novel_list_keeps_long_books_and_drops_test_shorts():
    assert include_curated_ebook("harry-potter", 79263)
    assert include_curated_ebook("se-classics", 39620)
    assert include_curated_ebook("lit2go", 121210)
    assert not include_curated_ebook("freekids", 1266)
    assert not include_curated_ebook("newsinlevels", 9000)
    assert not include_curated_ebook("onestop", 1000)
    assert not include_curated_ebook("lit2go", 782)
