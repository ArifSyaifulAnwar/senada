import 'dart:typed_data';

import 'package:excel/excel.dart' as ex;
import 'package:intl/intl.dart';

import '../Screen admin/service/admin_attendance_service.dart';

class AttendancePeriodCount {
  final HrdWorkPeriod period;
  final int workDays;
  final int present;
  final int late;
  final int sick;
  final int permit;
  final int absent;

  const AttendancePeriodCount(
    this.period,
    this.workDays,
    this.present,
    this.late,
    this.sick,
    this.permit,
    this.absent,
  );
}

class EmployeePeriodRecap {
  final String userId;
  final String name;
  final String department;
  final List<AttendancePeriodCount> periods;

  const EmployeePeriodRecap(
    this.userId,
    this.name,
    this.department,
    this.periods,
  );
}

class MultiPeriodAttendanceExport {
  static Uint8List? build(List<EmployeePeriodRecap> employees) {
    final workbook = ex.Excel.createExcel();
    final summary = workbook['Rekap Karyawan'];
    final detail = workbook['Per Periode'];
    workbook.delete('Sheet1');
    workbook.setDefaultSheet('Rekap Karyawan');

    ex.CellStyle style({
      String background = '#FFFFFF',
      String foreground = '#1E293B',
      bool bold = false,
      bool italic = false,
      int fontSize = 10,
      ex.HorizontalAlign align = ex.HorizontalAlign.Left,
      bool border = true,
      ex.NumFormat numberFormat = ex.NumFormat.standard_0,
    }) {
      final edge = ex.Border(
        borderStyle: border ? ex.BorderStyle.Thin : ex.BorderStyle.None,
        borderColorHex: ex.ExcelColor.fromHexString('#AED6F1'),
      );
      return ex.CellStyle(
        backgroundColorHex: ex.ExcelColor.fromHexString(background),
        fontColorHex: ex.ExcelColor.fromHexString(foreground),
        bold: bold,
        italic: italic,
        fontSize: fontSize,
        horizontalAlign: align,
        verticalAlign: ex.VerticalAlign.Center,
        numberFormat: numberFormat,
        leftBorder: edge,
        rightBorder: edge,
        topBorder: edge,
        bottomBorder: edge,
      );
    }

    final titleStyle = style(
      background: '#1E3A5F',
      foreground: '#FFFFFF',
      bold: true,
      fontSize: 14,
      align: ex.HorizontalAlign.Center,
      border: false,
    );
    final infoStyle = style(
      background: '#2E86C1',
      foreground: '#FFFFFF',
      italic: true,
      fontSize: 9,
      align: ex.HorizontalAlign.Center,
      border: false,
    );
    final heading = style(
      background: '#2E86C1',
      foreground: '#FFFFFF',
      bold: true,
      align: ex.HorizontalAlign.Center,
    );
    final normal = style();
    final alternate = style(background: '#EBF5FB');
    final normalNumber = style(align: ex.HorizontalAlign.Center);
    final alternateNumber = style(
      background: '#EBF5FB',
      align: ex.HorizontalAlign.Center,
    );
    final decimal = style(
      align: ex.HorizontalAlign.Center,
      numberFormat: ex.NumFormat.standard_2,
    );
    final alternateDecimal = style(
      background: '#EBF5FB',
      align: ex.HorizontalAlign.Center,
      numberFormat: ex.NumFormat.standard_2,
    );
    // Bulatkan nilai tersimpan, bukan hanya tampilan Excel.
    ex.DoubleCellValue twoDecimals(num value) =>
        ex.DoubleCellValue((value * 100).round() / 100);
    void put(
      ex.Sheet sheet,
      int col,
      int row,
      ex.CellValue value, [
      ex.CellStyle? style,
    ]) {
      final cell = sheet.cell(
        ex.CellIndex.indexByColumnRow(columnIndex: col, rowIndex: row),
      );
      cell.value = value;
      if (style != null) cell.cellStyle = style;
    }

    final first = employees.isEmpty || employees.first.periods.isEmpty
        ? null
        : employees.first.periods.first.period;
    final last = employees.isEmpty || employees.first.periods.isEmpty
        ? null
        : employees.first.periods.last.period;
    final periodLabel = first == null || last == null
        ? 'Tidak ada periode'
        : '${first.bulanLabel} - ${last.bulanLabel}';
    final printedAt = DateFormat(
      'dd MMM yyyy HH:mm',
      'id_ID',
    ).format(DateTime.now());

    void reportHeader(ex.Sheet sheet, int columnCount, String title) {
      put(sheet, 0, 0, ex.TextCellValue(title), titleStyle);
      sheet.merge(
        ex.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
        ex.CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: 0,
        ),
      );
      put(sheet, 0, 1, ex.TextCellValue('Periode: $periodLabel'), infoStyle);
      sheet.merge(
        ex.CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
        ex.CellIndex.indexByColumnRow(
          columnIndex: columnCount ~/ 2 - 1,
          rowIndex: 1,
        ),
      );
      put(
        sheet,
        columnCount ~/ 2,
        1,
        ex.TextCellValue('Dicetak: $printedAt'),
        infoStyle,
      );
      sheet.merge(
        ex.CellIndex.indexByColumnRow(
          columnIndex: columnCount ~/ 2,
          rowIndex: 1,
        ),
        ex.CellIndex.indexByColumnRow(
          columnIndex: columnCount - 1,
          rowIndex: 1,
        ),
      );
      sheet.setRowHeight(0, 30);
      sheet.setRowHeight(1, 20);
      sheet.setRowHeight(2, 10);
      sheet.setRowHeight(3, 32);
    }

    final headers = [
      'No',
      'ID Karyawan',
      'Nama',
      'Departemen',
      'Jumlah Periode',
      'Hari Kerja',
      'Hadir (termasuk terlambat)',
      'Terlambat',
      'Sakit',
      'Izin/Cuti',
      'Tidak Hadir (Alpa)',
      '% Hadir',
      '% Tidak Hadir (termasuk izin/sakit)',
      '% Terlambat',
      '% Sakit',
      '% Izin/Cuti',
      '% Alpa',
      'Rata-rata Hadir / Periode',
      'Penilaian',
    ];
    reportHeader(
      summary,
      headers.length,
      'REKAP ABSENSI KARYAWAN BEBERAPA PERIODE',
    );
    for (var i = 0; i < headers.length; i++) {
      put(summary, i, 3, ex.TextCellValue(headers[i]), heading);
      summary.setColumnWidth(
        i,
        i == 0
            ? 7
            : i == 2
            ? 30
            : (i == 3 || i == 6 || i == 10 || i == 12 || i == 17 ? 30 : 17),
      );
    }
    final detailHeaders = [
      'ID Karyawan',
      'Nama',
      'Departemen',
      'Periode',
      'Mulai',
      'Selesai',
      'Hari Kerja',
      'Hadir (termasuk terlambat)',
      'Terlambat',
      'Sakit',
      'Izin/Cuti',
      'Tidak Hadir (Alpa)',
      '% Hadir',
      '% Terlambat',
    ];
    reportHeader(detail, detailHeaders.length, 'RINCIAN ABSENSI PER PERIODE');
    for (var i = 0; i < detailHeaders.length; i++) {
      put(detail, i, 3, ex.TextCellValue(detailHeaders[i]), heading);
      detail.setColumnWidth(
        i,
        i == 1 ? 30 : (i == 3 || i == 7 || i == 11 ? 28 : 17),
      );
    }
    var detailRow = 4;
    for (var i = 0; i < employees.length; i++) {
      final employee = employees[i];
      final row = i + 4;
      final textStyle = i.isOdd ? alternate : normal;
      final numberStyle = i.isOdd ? alternateNumber : normalNumber;
      final work = employee.periods.fold<int>(0, (n, p) => n + p.workDays);
      final present = employee.periods.fold<int>(0, (n, p) => n + p.present);
      final late = employee.periods.fold<int>(0, (n, p) => n + p.late);
      final sick = employee.periods.fold<int>(0, (n, p) => n + p.sick);
      final permit = employee.periods.fold<int>(0, (n, p) => n + p.permit);
      final absent = employee.periods.fold<int>(0, (n, p) => n + p.absent);
      final fraction = work == 0 ? 0.0 : present / work;
      final rating = fraction >= .98
          ? 'Sangat Baik'
          : fraction >= .95
          ? 'Baik'
          : fraction >= .90
          ? 'Cukup'
          : fraction >= .85
          ? 'Kurang'
          : 'Buruk';
      final values = <ex.CellValue>[
        ex.IntCellValue(i + 1),
        ex.TextCellValue(employee.userId),
        ex.TextCellValue(employee.name),
        ex.TextCellValue(employee.department),
        ex.IntCellValue(employee.periods.length),
        ex.IntCellValue(work),
        ex.IntCellValue(present),
        ex.IntCellValue(late),
        ex.IntCellValue(sick),
        ex.IntCellValue(permit),
        ex.IntCellValue(absent),
        twoDecimals(fraction * 100),
        twoDecimals(work == 0 ? 0 : (work - present) * 100 / work),
        twoDecimals(work == 0 ? 0 : late * 100 / work),
        twoDecimals(work == 0 ? 0 : sick * 100 / work),
        twoDecimals(work == 0 ? 0 : permit * 100 / work),
        twoDecimals(work == 0 ? 0 : absent * 100 / work),
        twoDecimals(
          employee.periods.isEmpty ? 0 : present / employee.periods.length,
        ),
        ex.TextCellValue(work == 0 ? 'Belum ada hari kerja' : rating),
      ];
      for (var col = 0; col < values.length; col++) {
        put(
          summary,
          col,
          row,
          values[col],
          col == 1 || col == 2 || col == 3 || col == 18
              ? textStyle
              : col >= 11 && col <= 17
              ? (i.isOdd ? alternateDecimal : decimal)
              : numberStyle,
        );
      }
      summary.setRowHeight(row, 21);
      for (final p in employee.periods) {
        final d = detailRow++;
        final periodValues = <ex.CellValue>[
          ex.TextCellValue(employee.userId),
          ex.TextCellValue(employee.name),
          ex.TextCellValue(employee.department),
          ex.TextCellValue(p.period.bulanLabel),
          ex.TextCellValue(
            DateFormat('dd/MM/yyyy').format(p.period.tanggalMulai),
          ),
          ex.TextCellValue(
            DateFormat('dd/MM/yyyy').format(p.period.tanggalSelesai),
          ),
          ex.IntCellValue(p.workDays),
          ex.IntCellValue(p.present),
          ex.IntCellValue(p.late),
          ex.IntCellValue(p.sick),
          ex.IntCellValue(p.permit),
          ex.IntCellValue(p.absent),
          twoDecimals(p.workDays == 0 ? 0 : p.present * 100 / p.workDays),
          twoDecimals(p.workDays == 0 ? 0 : p.late * 100 / p.workDays),
        ];
        for (var col = 0; col < periodValues.length; col++) {
          put(
            detail,
            col,
            d,
            periodValues[col],
            col <= 3
                ? (d.isOdd ? alternate : normal)
                : col >= 12
                ? (d.isOdd ? alternateDecimal : decimal)
                : (d.isOdd ? alternateNumber : normalNumber),
          );
        }
        detail.setRowHeight(d, 21);
      }
    }
    summary.setColumnWidth(2, 30);
    detail.setColumnWidth(3, 22);
    final encoded = workbook.encode();
    return encoded == null ? null : Uint8List.fromList(encoded);
  }
}
