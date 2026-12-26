"""What the library has."""

_books = {}


def reset():
    _books.clear()


def add_book(book_id, title, author, copies=1):
    if copies < 1:
        raise ValueError("a book needs at least one copy")
    _books[book_id] = {"id": book_id, "title": title, "author": author, "copies": copies}


def get_book(book_id):
    return _books.get(book_id)
