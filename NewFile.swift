// Mục "Tạo file mới" khi nhấp chuột phải trong Finder (dùng chung cho tiện ích Finder và app chính)

import Foundation

enum NewFileKind {
    struct Kind { let name: String; let ext: String; let content: String }
    static let all: [Kind] = [
        Kind(name: "Văn bản", ext: "txt", content: ""),
        Kind(name: "Markdown", ext: "md", content: "# \n"),
        Kind(name: "GDScript (Godot)", ext: "gd", content: "extends Node\n\n\nfunc _ready() -> void:\n\tpass\n"),
        Kind(name: "Python", ext: "py", content: ""),
        Kind(name: "JavaScript", ext: "js", content: ""),
        Kind(name: "TypeScript", ext: "ts", content: ""),
        Kind(name: "JSON", ext: "json", content: "{\n}\n"),
        Kind(name: "HTML", ext: "html", content: """
        <!DOCTYPE html>
        <html lang="vi">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title></title>
        </head>
        <body>

        </body>
        </html>

        """),
        Kind(name: "CSS", ext: "css", content: ""),
        Kind(name: "Swift", ext: "swift", content: "import Foundation\n\n"),
        Kind(name: "Shell script", ext: "sh", content: "#!/bin/zsh\n\n"),
        Kind(name: "CSV", ext: "csv", content: ""),
    ]
}
