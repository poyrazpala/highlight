#!/bin/sh
# Download the open sources of the dictionary (about 1.1 GB) to build/sources.
# Wiktionary extracts: kaikki.org, CC BY-SA. Sentence pairs: tatoeba.org, CC BY 2.0 FR.
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/sources
cd build/sources

fetch() {
    [ -s "$1" ] && return
    echo "$1"
    curl --fail --location --retry 3 --output "$1.part" "$2"
    mv "$1.part" "$1"
}

kaikki=https://kaikki.org
tatoeba=https://downloads.tatoeba.org/exports/per_language
fetch kaikki-en.jsonl.gz "$kaikki/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"
fetch kaikki-tr.jsonl "$kaikki/dictionary/Turkish/kaikki.org-dictionary-Turkish.jsonl"
fetch trwiktionary.jsonl.gz "$kaikki/trwiktionary/raw-wiktextract-data.jsonl.gz"
fetch tatoeba-en.tsv.bz2 "$tatoeba/eng/eng_sentences.tsv.bz2"
fetch tatoeba-tr.tsv.bz2 "$tatoeba/tur/tur_sentences.tsv.bz2"
fetch tatoeba-links.tsv.bz2 "$tatoeba/tur/tur-eng_links.tsv.bz2"
