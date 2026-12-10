---
title: 2fold Feature Tour
tags: [markdown, reader, editor]
description: Everything 2fold can draw, on one page.
---

# Welcome to 2fold

2fold reads and edits Markdown files. Everything on this page is drawn from plain text.
Press **⌘E** to see and edit the text behind it, or **⌘⌥E** to see both side by side.

## Text

Plain paragraphs, **bold**, *italic*, ***both***, ~~struck out~~, ==highlighted==,
`inline code`, H~2~O and x^2^, plus links: [Apple](https://www.apple.com),
<https://example.org>, and a jump to [the tables section](#tables).

> A quote can hold several paragraphs.
>
> — and other things, like **bold text**.

---

## Lists

- Shopping
  - Coffee beans
  - Milk
- Errands
  1. Post office
  2. Bank

### Tasks

Click a box to tick it. 2fold writes the change back into the file.

- [x] Design the icon
- [ ] Write the README
- [ ] Ship version 1.0

## Tables

| Device       | Where        | Status | Price (AED) |
|:-------------|:------------:|:------:|------------:|
| Mac Studio   | Office       | ✅     |      9,999  |
| Raspberry Pi | Garage shelf | ⚠️     |        280  |
| Printer H2D  | Workshop     | ✅     |      7,450  |

## Code

```swift
import SwiftUI

struct Greeting: View {
    let name: String
    var body: some View {
        Text("Hello, \(name)!")   // 2fold colours over 200 languages
    }
}
```

```bash
./build.sh --install && open /Applications/2fold.app
```

```json
{ "name": "2fold", "version": "1.0", "offline": true }
```

## Notes and warnings

> [!NOTE]
> Useful information people should know, even when skimming.

> [!TIP]
> Helpful advice for doing things better.

> [!IMPORTANT]
> Key information people need to know.

> [!WARNING]
> Urgent information that needs attention right away.

> [!CAUTION]
> Advice about risks or negative outcomes.

## Maths

The area of a circle is $A = \pi r^2$, and the quadratic formula is:

$$
x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
$$

## Diagrams

```mermaid
flowchart LR
    A[Markdown file] --> B{2fold}
    B -->|Read| C[Clean page]
    B -->|Edit| D[Text with colours]
    B -->|Space bar in Finder| E[Quick preview]
```

## العربية

يعرض 2fold الفقرات العربية من اليمين إلى اليسار تلقائياً، والفقرات الإنجليزية من اليسار إلى اليمين، في الملف نفسه ودون أي إعداد.

- البند الأول في القائمة
- البند الثاني مع كلمة English في وسطه
- [ ] مهمة لم تُنجز بعد

| الجهاز | المكان | الحالة |
|:-------|:------:|:------:|
| حاسوب Mac | المكتب | يعمل |
| طابعة ثلاثية الأبعاد | الورشة | قيد الصيانة |

> [!TIP]
> يمكن كتابة الملاحظات بالعربية أيضاً.

## More

Footnotes work too.[^1] Emoji shortcodes become pictures: :tada: :rocket: :coffee:

Press <kbd>⌘</kbd> <kbd>F</kbd> to find text on the page.

<details>
<summary>Click to open a folded section</summary>

Hidden content, with **Markdown** inside.

</details>

Term
: Its definition, written on the next line after a colon.

[^1]: This is the footnote. The little arrow takes you back.
