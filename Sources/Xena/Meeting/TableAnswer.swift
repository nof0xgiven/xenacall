import Foundation

/// Parse only complete, unambiguous rows in the folder-scoped passages, including older uploads.
struct TableAnswer {
    let answer: String
    let source: SuggestionSource

    private struct Amount {
        let value: Decimal
        let unit: String

        init?(_ cell: String) {
            guard let match = cell.wholeMatch(of: /([-+]?)([$£€]?)(\d{1,3}(?:,\d{3})+|\d+)(\.\d+)?(%?)/),
                  match.2.isEmpty || match.5.isEmpty,
                  let value = Decimal(string: String(match.1) + match.3.replacingOccurrences(of: ",", with: "") + String(match.4 ?? ""), locale: locale)
            else { return nil }
            self.value = value
            unit = String(match.2) + match.5
        }

        func display(_ number: Decimal) -> String {
            unit == "%" ? format(number) + unit : unit + format(number)
        }
    }

    private static let locale = Locale(identifier: "en_US_POSIX")
    private static func format(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0...2)))
    }

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static func month(_ word: Substring) -> Int? {
        months.firstIndex { $0 == word || $0.prefix(3) == word || (word == "sept" && $0 == "september") }
    }

    private struct Row {
        let cells: [String]
        let month: Int?
        let year: Int?
        var label: String { cells[0] }
        var order: Int { (year ?? 0) * 12 + (month ?? 0) }

        init?(_ cells: [String]) {
            let period = cells[0].lowercased()
            if let date = period.wholeMatch(of: /(\d{4})-(0[1-9]|1[0-2])/), let number = Int(date.2) {
                year = Int(date.1)
                month = number - 1
            } else if let date = period.wholeMatch(of: /([a-z]+)\.?(?:[ ,]+(\d{4}))?/), let number = TableAnswer.month(date.1) {
                year = date.2.flatMap { Int($0) }
                month = number
            } else if period.wholeMatch(of: /\d{4}/) != nil {
                year = Int(period)
                month = nil
            } else { return nil } // Partial periods, subtotals and notes are not comparable.
            self.cells = cells
        }
    }

    private struct Table {
        let headers: [String]
        let rows: [Row]

        static func parse(_ text: String) -> [Table] {
            var tables = [Table]()
            var lines = [[String]]()
            func flush() {
                defer { lines.removeAll() }
                guard let headers = lines.first, headers.count >= 2 else { return }
                let rows = lines.dropFirst().filter { $0.count == headers.count }.compactMap(Row.init)
                guard !rows.isEmpty else { return }
                tables.append(Table(headers: headers, rows: rows.sorted { $0.order < $1.order }))
            }
            for line in text.split(whereSeparator: \.isNewline) {
                let line = line.trimmingCharacters(in: .whitespaces)
                guard line.hasPrefix("|"), line.hasSuffix("|"), line.count > 2 else { flush(); continue }
                let cells = line.dropFirst().dropLast().split(separator: "|", omittingEmptySubsequences: false).map {
                    $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
                }
                if cells.allSatisfy({ $0.wholeMatch(of: /:?-+:?/) != nil }) { continue }
                if let first = cells.first, ["period", "month", "year", "date"].contains(first.lowercased()) { flush() }
                lines.append(cells)
            }
            flush()
            return tables
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map {
            switch $0 {
            case "spent", "spending": "spend"
            case "customers": "customer"
            case "costs": "cost"
            default: String($0)
            }
        })
    }

    static func find(in passages: [SuggestionPassage], question: String, date: Date?) -> TableAnswer? {
        guard InformationRequest.matches(question), let date else { return nil }
        let question = question.lowercased().replacingOccurrences(of: "-", with: " ")
        let terms = words(question)
        guard terms.isDisjoint(with: ["why", "predict", "estimate", "quarter", "quarters", "weekly", "excluding"]) else { return nil }
        let comparing = question.contains(/\b(?:month|year) (?:over|on) (?:month|year)\b/)
            || !terms.isDisjoint(with: ["compare", "change", "difference", "growth", "increase", "decrease", "drop", "vs", "versus", "mom", "yoy"])
        var matches = [TableAnswer]()
        for passage in passages {
            guard case .document = passage.source.origin else { continue }
            for table in Table.parse(passage.text) {
                guard let rows = periods(in: table, question: question, date: date, comparison: comparing) else { continue }
                let columns = table.headers.indices.dropFirst().filter { column in
                    let header = words(table.headers[column]).subtracting(["total", "usd", "eur", "gbp", "monthly", "the", "of"])
                    return !header.isEmpty && header.isSubset(of: terms)
                }
                if let derived = derivedMetric(rows: rows, headers: table.headers, terms: terms, source: passage.source) {
                    matches.append(derived)
                } else if !columns.isEmpty {
                    guard let answer = calculate(rows: rows, columns: columns, headers: table.headers,
                                                 terms: terms, comparison: comparing, source: passage.source) else { return nil }
                    matches.append(answer)
                }
            }
        }
        return matches.count == 1 ? matches.first : nil
    }

    private static func periods(in table: Table, question: String, date: Date, comparison: Bool) -> [Row]? {
        let rows = table.rows
        let named = question.split { !$0.isLetter }.compactMap(month)
        let years = question.matches(of: /\b(?:19|20)\d{2}\b/).compactMap { Int($0.output) }
        let calendar = Calendar(identifier: .gregorian)
        let current = calendar.component(.year, from: date) * 12 + calendar.component(.month, from: date) - 1
        let annual = question.contains(/\b(?:year over year|year on year|yoy)\b/)
        let annualRows = rows.allSatisfy { $0.month == nil }
        guard annualRows || rows.allSatisfy({ $0.month != nil }),
              !annualRows || !question.contains(/\bmonths?\b/),
              annualRows || !named.isEmpty || years.isEmpty else { return nil }
        if question.contains("last year") {
            guard annualRows, named.isEmpty, years.isEmpty else { return nil }
            let last = rows.filter { $0.year == current / 12 - 1 }
            return last.count == 1 ? last : nil
        }
        if !named.isEmpty || !years.isEmpty {
            var selected = rows.filter { row in
                (named.isEmpty || row.month.map(named.contains) == true) && (years.isEmpty || row.year.map(years.contains) == true)
            }
            if annual, let latest = selected.last, latest.year != nil {
                selected = rows.filter { $0.order == latest.order || $0.order == latest.order - 12 }
            }
            let count = annual ? 2 : max(named.count, years.count)
            guard selected.count == count, Set(selected.map(\.order)).count == count else { return nil }
            guard Set(named) == Set(selected.compactMap(\.month)), Set(years).isSubset(of: Set(selected.compactMap(\.year))) else { return nil }
            if selected.count == 2, !annual {
                if !comparison, question.contains(/\b(?:to|through|thru|until|between)\b/) {
                    let bounds = selected[0].order...selected[1].order
                    let step = annualRows ? 12 : 1
                    let range = rows.filter { bounds.contains($0.order) }
                    guard range.map(\.order) == Array(stride(from: bounds.lowerBound, through: bounds.upperBound, by: step)) else { return nil }
                    return range
                }
                if named.count == 2, selected.first?.month != named.first { selected.reverse() }
                if annualRows, selected.first?.year != years.first { selected.reverse() }
                if question.contains(/\b(?:with|against|vs|versus)\b/) { selected.reverse() }
            }
            return selected
        }
        let count: Int
        if let match = question.firstMatch(of: /\b(?:past|last|previous) (one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\d+) months?\b/) {
            let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
            count = Int(match.1) ?? numbers.firstIndex(of: String(match.1)).map { $0 + 1 } ?? 0
        } else if question.contains(/\b(?:month over month|month on month|mom)\b/) || annual { count = 2 }
        else if question.contains("last month") { count = 1 }
        else { return nil }
        guard (1...12).contains(count) else { return nil }
        guard !annualRows || annual else { return nil }
        let end = annualRows ? (current / 12 - 1) * 12 : current - 1
        let step = annual ? 12 : 1
        let requested = (0..<count).reversed().map { end - step * $0 }
        let selected = requested.compactMap { order -> Row? in
            let hits = rows.filter { $0.year == nil ? $0.month == order % 12 : $0.order == order }
            return hits.count == 1 ? hits[0] : nil
        }
        guard selected.count == count, Set(selected.map(\.order)).count == count else { return nil }
        return selected
    }

    private static func derivedMetric(rows: [Row], headers: [String], terms: Set<String>, source: SuggestionSource) -> TableAnswer? {
        guard rows.count == 1, let row = rows.first else { return nil }
        let names = headers.map { $0.lowercased() }
        guard Set(names).count == names.count else { return nil }
        var source = source
        if terms.contains("cac") || terms.isSuperset(of: ["customer", "acquisition", "cost"]) {
            guard let spend = names.firstIndex(of: "acquisition spend"), let customers = names.firstIndex(of: "new customers"),
                  let amount = Amount(row.cells[spend]), amount.unit != "%", amount.value >= 0,
                  let count = Int(row.cells[customers].replacingOccurrences(of: ",", with: "")), count > 0 else { return nil }
            let result = amount.display(amount.value / Decimal(count))
            source.calculation = "Acquisition spend ÷ new customers: \(row.cells[spend]) ÷ \(row.cells[customers]) ≈ \(result)"
            return TableAnswer(answer: "\(row.label) customer acquisition cost: \(result)", source: source)
        }
        if terms.contains("valuation") && terms.contains("multiple") {
            guard let valuation = names.firstIndex(of: "valuation"), let revenue = names.firstIndex(of: "annual revenue"),
                  let price = Amount(row.cells[valuation]), let sales = Amount(row.cells[revenue]),
                  price.unit == sales.unit, sales.unit != "%", sales.value > 0 else { return nil }
            let result = format(price.value / sales.value) + "×"
            source.calculation = "Valuation ÷ annual revenue: \(row.cells[valuation]) ÷ \(row.cells[revenue]) ≈ \(result)"
            return TableAnswer(answer: "\(row.label) valuation multiple: \(result) annual revenue", source: source)
        }
        if terms.isSuperset(of: ["revenue", "retention"]), !terms.contains("gross") {
            guard let start = names.firstIndex(of: "starting revenue"), let end = names.firstIndex(of: "ending revenue from existing customers"),
                  let initial = Amount(row.cells[start]), let retained = Amount(row.cells[end]),
                  initial.unit == retained.unit, initial.unit != "%", initial.value > 0 else { return nil }
            let result = format(retained.value / initial.value * 100) + "%"
            source.calculation = "Ending revenue from existing customers ÷ starting revenue: \(row.cells[end]) ÷ \(row.cells[start]) × 100 ≈ \(result)"
            return TableAnswer(answer: "\(row.label) net revenue retention: \(result)", source: source)
        }
        return nil
    }

    private static func calculate(rows: [Row], columns: [Int], headers: [String], terms: Set<String>,
                                  comparison: Bool, source: SuggestionSource) -> TableAnswer? {
        var source = source
        if columns.count == 2, rows.count == 1, let row = rows.first,
           let actual = columns.first(where: { words(headers[$0]).contains("actual") }),
           let forecast = columns.first(where: { words(headers[$0]).contains("forecast") }),
           words(headers[actual]).subtracting(["actual"]) == words(headers[forecast]).subtracting(["forecast"]),
           let a = Amount(row.cells[actual]), let f = Amount(row.cells[forecast]), a.unit == f.unit {
            let delta = a.unit == "%" ? format(a.value - f.value) + " pp" : a.display(a.value - f.value)
            source.calculation = "Actual − forecast: \(row.cells[actual]) − \(row.cells[forecast]) = \(delta)"
            return TableAnswer(answer: "\(row.label) · \(headers[actual]) \(row.cells[actual]) vs forecast \(row.cells[forecast]) (\(delta)).", source: source)
        }
        guard columns.count == 1, let column = columns.first else { return nil }
        let header = headers[column]
        let qualifiers: Set<String> = ["net", "gross", "forecast", "actual", "retention", "acquisition", "multiple", "valuation", "per"]
        guard terms.intersection(qualifiers).isSubset(of: words(header)) else { return nil }
        let amounts = rows.compactMap { Amount($0.cells[column]) }
        guard let first = amounts.first, let last = amounts.last, amounts.count == rows.count,
              amounts.allSatisfy({ $0.unit == first.unit }) else { return nil }
        let values = rows.map { $0.cells[column] }
        let pairs = rows.map { "\($0.label) \($0.cells[column])" }.joined(separator: " · ")
        var answer = "\(header): \(pairs)"
        let average = !terms.isDisjoint(with: ["average", "mean", "avg"])
        if average || (!comparison && !terms.isDisjoint(with: ["total", "sum", "combined"])) {
            guard !average || !comparison, average || first.unit != "%" else { return nil }
            let sum = amounts.reduce(Decimal.zero) { $0 + $1.value }
            let result = first.display(average ? sum / Decimal(rows.count) : sum)
            let formula = values.joined(separator: " + ")
            source.calculation = (average ? "(\(formula)) ÷ \(rows.count)" : formula) + " ≈ \(result)"
            answer = "\(average ? "Average" : "Total") \(header): \(result)\n\(pairs)"
        } else if comparison {
            guard rows.count == 2 else { return nil }
            let delta = last.value - first.value
            let change = first.unit == "%" ? format(delta) + " pp" : first.display(delta)
            var formula = "\(values[1]) − \(values[0]) = \(change)"
            answer += "\nChange: \(change)"
            if first.value > 0 && first.unit != "%" {
                let rate = format(delta / first.value * 100) + "%"
                answer += " (\(rate))"
                formula += "\n\(change) ÷ \(values[0]) × 100 ≈ \(rate)"
            }
            source.calculation = formula
        } else {
            source.calculation = "\(header) · \(pairs)"
        }
        return TableAnswer(answer: answer, source: source)
    }
}
