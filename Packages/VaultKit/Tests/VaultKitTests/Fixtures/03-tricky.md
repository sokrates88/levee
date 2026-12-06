# Tricky cases

Code fences containing fences:

````md
```swift
let x = 1
```
````

Backtick in inline code: `` ` `` and `a|b`.

Table with alignment and CJK:

| links | mitte | rechts |
| :--- | :---: | ---: |
| alpha | 中文内容 | 100 |
| **bold** | `code` | 200 |

Escapes: \*not italic\*, \[not a link\], \# not a heading.

Autolinks: <https://example.com> and <test@example.com>.

Setext looking line
---

Nested lists:

- one
  - two
    1. three
    2. four
- five

Task inside quote:

> - [ ] quoted task
> - [x] quoted done

Emoji and combining marks: 👩‍👩‍👧‍👦 🇩🇪 é ñ ü ß

Very long paragraph without newlines to stress the inline scanner: **a** *b* ~~c~~ ==d== `e` [f](g) #h [[i]] ![[j.png]] **k** *l* ~~m~~ ==n== `o` [p](q) #r
