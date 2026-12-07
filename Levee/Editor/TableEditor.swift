import MarkdownCore
import SwiftUI

/// A table you can actually edit: a rounded card of text fields, the header row
/// shaded, rows and columns added from the bottom bar. It is a sheet, not an
/// inline grid, because a cell needs a caret of its own — and on the page the
/// same table is still ordinary Markdown text.
struct TableEditorSheet: View {
    let palette: LeveePalette
    let onSave: ([[String]]) -> Void
    let onCancel: () -> Void

    @State private var cells: [[String]]
    @State private var columns: Int
    @Environment(\.dismiss) private var dismiss

    init(palette: LeveePalette,
         rows: [[String]],
         onSave: @escaping ([[String]]) -> Void,
         onCancel: @escaping () -> Void) {
        self.palette = palette
        self.onSave = onSave
        self.onCancel = onCancel
        let width = rows.map(\.count).max() ?? 1
        var padded = rows.isEmpty ? [["", ""]] : rows
        for index in padded.indices {
            while padded[index].count < width { padded[index].append("") }
        }
        _cells = State(initialValue: padded)
        _columns = State(initialValue: max(width, 1))
    }

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                VStack(alignment: .center, spacing: 0) {
                    ForEach(cells.indices, id: \.self) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<columns, id: \.self) { column in
                                cell(row: row, column: column)
                                    .frame(width: 116, alignment: .leading)
                                if column < columns - 1 {
                                    Rectangle()
                                        .fill(palette.hairline)
                                        .frame(width: 0.5)
                                }
                            }
                        }
                        .background(row == 0 ? palette.field : palette.background)
                        if row < cells.count - 1 {
                            Rectangle()
                                .fill(palette.hairline)
                                .frame(height: 0.5)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(palette.hairline, lineWidth: 0.5)
                )
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollIndicators(.hidden)
            .background(palette.background)
            .navigationTitle("Table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        onCancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onSave(cells)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    Button("Add Row") { addRow() }
                    Button("Add Column") { addColumn() }
                    Spacer()
                    if cells.count > 1 {
                        Button("Remove Row") { removeRow() }
                            .foregroundStyle(.red)
                    }
                }
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(palette.background)
                .overlay(alignment: .top) {
                    Rectangle().fill(palette.hairline).frame(height: 0.5)
                }
            }
        }
        .tint(palette.accent)
    }

    private func cell(row: Int, column: Int) -> some View {
        TextField(row == 0 ? "Heading" : "Cell",
                  text: Binding(
                    get: {
                        guard row < cells.count, column < cells[row].count else { return "" }
                        return cells[row][column]
                    },
                    set: { value in
                        guard row < cells.count else { return }
                        while cells[row].count <= column { cells[row].append("") }
                        cells[row][column] = value
                    }))
            .font(.system(size: row == 0 ? 16 : 16,
                          weight: row == 0 ? .semibold : .regular))
            .foregroundStyle(palette.text)
            .textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
    }

    private func addRow() {
        cells.append(Array(repeating: "", count: columns))
    }

    private func addColumn() {
        columns += 1
        for index in cells.indices { cells[index].append("") }
    }

    private func removeRow() {
        guard cells.count > 1 else { return }
        cells.removeLast()
    }
}

/// Turns a block of Markdown table lines into rows of cell text and back.
enum TableMarkdown {
    static func rows(from lines: [String]) -> [[String]] {
        var result: [[String]] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("|") else { continue }
            // The `|---|` row is syntax.
            let bare = trimmed.replacingOccurrences(of: " ", with: "")
            if bare.replacingOccurrences(of: "|", with: "")
                .replacingOccurrences(of: "-", with: "")
                .replacingOccurrences(of: ":", with: "").isEmpty { continue }
            let ns = line as NSString
            var row: [String] = []
            for range in TableCells.parse(line: line) {
                guard NSMaxRange(range) <= ns.length else { continue }
                row.append(ns.substring(with: range))
            }
            if !row.isEmpty { result.append(row) }
        }
        return result
    }

    static func lines(from rows: [[String]]) -> [String] {
        guard let header = rows.first else { return [] }
        let columns = rows.map(\.count).max() ?? header.count
        func padded(_ row: [String]) -> [String] {
            var copy = row
            while copy.count < columns { copy.append("") }
            return copy
        }
        func line(_ row: [String]) -> String {
            "| " + padded(row).joined(separator: " | ") + " |"
        }
        var result = [line(header)]
        result.append("| " + Array(repeating: "---", count: columns).joined(separator: " | ") + " |")
        for row in rows.dropFirst() { result.append(line(row)) }
        return result
    }
}
