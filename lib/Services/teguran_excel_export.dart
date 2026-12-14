import 'dart:typed_data';

import 'package:excel/excel.dart' as ex;
import 'package:intl/intl.dart';

import 'package:absensikaryawan/Services/teguran_service.dart';
import 'package:absensikaryawan/models/employee_models.dart';

class TeguranExcelExport {
  static Uint8List? build({
    required List<EmployeeApiData> employees,
    required List<TeguranData> warnings,
    DateTime? generatedAt,
  }) {
    final book = ex.Excel.createExcel();
    final summary = book['Ringkasan Karyawan'];
    final detail = book['Daftar Teguran'];
    book.delete('Sheet1');
    book.setDefaultSheet('Ringkasan Karyawan');

    final titleStyle = ex.CellStyle(
      backgroundColorHex: ex.ExcelColor.fromHexString('#173B61'),
      fontColorHex: ex.ExcelColor.fromHexString('#FFFFFF'),
      bold: true,
      fontSize: 16,
      verticalAlign: ex.VerticalAlign.Center,
    );
    final subtitleStyle = ex.CellStyle(
      backgroundColorHex: ex.ExcelColor.fromHexString('#EAF4FF'),
      fontColorHex: ex.ExcelColor.fromHexString('#173B61'),
      verticalAlign: ex.VerticalAlign.Center,
    );
    final headerStyle = ex.CellStyle(
      backgroundColorHex: ex.ExcelColor.fromHexString('#1769AA'),
      fontColorHex: ex.ExcelColor.fromHexString('#FFFFFF'),
      bold: true,
      textWrapping: ex.TextWrapping.WrapText,
      verticalAlign: ex.VerticalAlign.Center,
    );
    final normalStyle = ex.CellStyle(
      fontColorHex: ex.ExcelColor.fromHexString('#142A44'),
      verticalAlign: ex.VerticalAlign.Center,
    );
    final alternateStyle = ex.CellStyle(
      backgroundColorHex: ex.ExcelColor.fromHexString('#F0F6FC'),
      fontColorHex: ex.ExcelColor.fromHexString('#142A44'),
      verticalAlign: ex.VerticalAlign.Center,
    );
    ex.CellStyle wrappedStyle(bool alternate) => ex.CellStyle(
      backgroundColorHex: alternate
          ? ex.ExcelColor.fromHexString('#F0F6FC')
          : ex.ExcelColor.fromHexString('#FFFFFF'),
      fontColorHex: ex.ExcelColor.fromHexString('#142A44'),
      textWrapping: ex.TextWrapping.WrapText,
      verticalAlign: ex.VerticalAlign.Top,
    );

    void row(
      ex.Sheet sheet,
      int index,
      List<ex.CellValue> values,
      ex.CellStyle style, {
      Map<int, ex.CellStyle> columnStyles = const {},
    }) {
      for (var col = 0; col < values.length; col++) {
        final cell = sheet.cell(
          ex.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: index),
        );
        cell.value = values[col];
        cell.cellStyle = columnStyles[col] ?? style;
      }
    }

    ex.TextCellValue text(String? value) => ex.TextCellValue(value ?? '');
    String date(DateTime value) => DateFormat('dd/MM/yyyy').format(value);
    String dateTime(DateTime value) =>
        DateFormat('dd/MM/yyyy HH:mm').format(value);

    final people =
        <
          String,
          ({String name, String department, String job, String status})
        >{};
    for (final employee in employees) {
      final userId = employee.userId.trim();
      if (userId.isEmpty) continue;
      people[userId] = (
        name: employee.name,
        department: employee.department ?? '',
        job: employee.jobPosition ?? '',
        status: employee.statusDisplay,
      );
    }
    final byUser = <String, List<TeguranData>>{};
    for (final warning in warnings) {
      byUser.putIfAbsent(warning.userId, () => []).add(warning);
      people.putIfAbsent(
        warning.userId,
        () => (
          name: warning.userName ?? warning.userId,
          department: warning.department ?? '',
          job: warning.jobPosition ?? '',
          status: 'Tidak ada di daftar karyawan',
        ),
      );
    }
    final ids = people.keys.toList()
      ..sort(
        (a, b) => people[a]!.name.toLowerCase().compareTo(
          people[b]!.name.toLowerCase(),
        ),
      );
    final warnedCount = byUser.values.where((items) => items.isNotEmpty).length;
    final printedAt = dateTime(generatedAt ?? DateTime.now());

    row(summary, 0, [
      text('REKAP TEGURAN SELURUH KARYAWAN'),
      ...List.generate(10, (_) => text('')),
    ], titleStyle);
    summary.merge(
      ex.CellIndex.indexByString('A1'),
      ex.CellIndex.indexByString('K1'),
    );
    row(summary, 1, [
      text(
        'Dicetak: $printedAt | Karyawan: ${ids.length} | '
        'Pernah ditegur: $warnedCount | Total teguran: ${warnings.length}',
      ),
      ...List.generate(10, (_) => text('')),
    ], subtitleStyle);
    summary.merge(
      ex.CellIndex.indexByString('A2'),
      ex.CellIndex.indexByString('K2'),
    );
    summary.setRowHeight(0, 38);
    summary.setRowHeight(1, 28);
    summary.setRowHeight(2, 10);
    summary.setRowHeight(3, 36);
    row(summary, 3, [
      text('ID Karyawan'),
      text('Nama'),
      text('Departemen'),
      text('Jabatan'),
      text('Status Karyawan'),
      text('Total'),
      text('Verbal'),
      text('SP1'),
      text('SP2'),
      text('SP3'),
      text('Teguran Terakhir'),
    ], headerStyle);

    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      final person = people[id]!;
      final items = byUser[id] ?? const <TeguranData>[];
      final lastDate = items.isEmpty
          ? ''
          : date(
              items
                  .map((t) => t.tanggal)
                  .reduce((a, b) => a.isAfter(b) ? a : b),
            );
      int count(String level) =>
          items.where((t) => t.level.toUpperCase() == level).length;
      row(summary, i + 4, [
        text(id),
        text(person.name),
        text(person.department),
        text(person.job),
        text(person.status),
        ex.IntCellValue(items.length),
        ex.IntCellValue(count('VERBAL')),
        ex.IntCellValue(count('SP1')),
        ex.IntCellValue(count('SP2')),
        ex.IntCellValue(count('SP3')),
        text(lastDate),
      ], i.isOdd ? alternateStyle : normalStyle);
      summary.setRowHeight(i + 4, 28);
    }

    row(detail, 0, [
      text('DAFTAR SELURUH TEGURAN KARYAWAN'),
      ...List.generate(11, (_) => text('')),
    ], titleStyle);

    detail.merge(
      ex.CellIndex.indexByString('A1'),
      ex.CellIndex.indexByString('L1'),
    );
    row(detail, 1, [
      text('Dicetak: $printedAt | Total teguran: ${warnings.length}'),
      ...List.generate(11, (_) => text('')),
    ], subtitleStyle);
    detail.merge(
      ex.CellIndex.indexByString('A2'),
      ex.CellIndex.indexByString('L2'),
    );
    detail.setRowHeight(0, 38);
    detail.setRowHeight(1, 28);
    detail.setRowHeight(2, 10);
    detail.setRowHeight(3, 36);
    row(detail, 3, [
      text('No'),
      text('Tanggal'),
      text('ID Karyawan'),
      text('Nama'),
      text('Departemen'),
      text('Jabatan'),
      text('Level'),
      text('No Surat'),
      text('Judul'),
      text('Deskripsi'),
      text('Dibuat Oleh'),
      text('Dibuat Pada'),
    ], headerStyle);
    final ordered = warnings.toList()
      ..sort((a, b) {
        final byDate = b.tanggal.compareTo(a.tanggal);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    for (var i = 0; i < ordered.length; i++) {
      final t = ordered[i];
      final person = people[t.userId];
      row(
        detail,
        i + 4,
        [
          ex.IntCellValue(i + 1),
          text(date(t.tanggal)),
          text(t.userId),
          text(t.userName ?? person?.name),
          text(t.department ?? person?.department),
          text(t.jobPosition ?? person?.job),
          text(t.level),
          text(t.noSurat),
          text(t.judul),
          text(t.deskripsi),
          text(t.issuedByName ?? t.issuedBy),
          text(dateTime(t.createdAt)),
        ],
        i.isOdd ? alternateStyle : normalStyle,
        columnStyles: {8: wrappedStyle(i.isOdd), 9: wrappedStyle(i.isOdd)},
      );
      final longest = [
        t.judul.length / 36,
        (t.deskripsi?.length ?? 0) / 52,
      ].reduce((a, b) => a > b ? a : b);
      final lines = longest.ceil().clamp(1, 9);
      detail.setRowHeight(i + 4, (lines * 16 + 14).toDouble());
    }
    const summaryWidths = [
      18.0,
      32.0,
      25.0,
      27.0,
      22.0,
      10.0,
      10.0,
      9.0,
      9.0,
      9.0,
      20.0,
    ];
    for (var col = 0; col < summaryWidths.length; col++) {
      summary.setColumnWidth(col, summaryWidths[col]);
    }
    const detailWidths = [
      7.0,
      16.0,
      18.0,
      32.0,
      25.0,
      27.0,
      11.0,
      25.0,
      42.0,
      60.0,
      30.0,
      21.0,
    ];
    for (var col = 0; col < detailWidths.length; col++) {
      detail.setColumnWidth(col, detailWidths[col]);
    }
    final encoded = book.encode();
    return encoded == null ? null : Uint8List.fromList(encoded);
  }
}
