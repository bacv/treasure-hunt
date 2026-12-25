import sys

VOICE = 510 * 256 * 4
KEPT = (3, 21, 26)

source, target = sys.argv[1:3]
book = {}
with open(f"{source}/lexicon-us-en.txt", encoding="utf-8") as lines:
    for line in lines:
        word, *sounds = line.split()
        book.setdefault(word.lower(), "".join(sounds))
with open(f"{target}/lexicon.txt", "w", encoding="utf-8", newline="\n") as out:
    for word in sorted(book, key=lambda w: w + " "):
        out.write(f"{word} {book[word]}\n")
with open(f"{source}/voices.bin", "rb") as voices, open(f"{target}/voices.bin", "wb") as out:
    index = 0
    while one := voices.read(VOICE):
        out.write(one if index in KEPT else bytes(len(one)))
        index += 1
