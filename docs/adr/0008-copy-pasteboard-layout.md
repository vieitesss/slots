# A Copy puts one file URL plus PNG item per file on the pasteboard

Each copied file is one pasteboard item with `public.file-url`, pointing at a
temp file in `Caches/Copies/<id>`, plus `public.png`, and no text. A 24 h sweep
deletes copy folders, keeping those the pasteboard still references.

## Considered Options

- Text on the item.
- An image-only item.
