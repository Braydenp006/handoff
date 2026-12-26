"""Who has which book until when. Days are whole numbers."""

LENGTH = 21


def lend(member, book_id, day):
    return {"member": member["id"], "book": book_id, "due": day + LENGTH, "renewed": 0}


def is_late(loan, day):
    return day > loan["due"]
