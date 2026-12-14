import 'package:excel/excel.dart' as ex;
import 'package:flutter_test/flutter_test.dart';

import 'package:absensikaryawan/Services/teguran_excel_export.dart';
import 'package:absensikaryawan/Services/teguran_service.dart';
import 'package:absensikaryawan/models/employee_models.dart';

void main() {
  test('ekspor memuat semua karyawan dan seluruh teguran', () {
    EmployeeApiData employee(String id, String name) => EmployeeApiData(
      id: int.parse(id),
      userId: id,
      name: name,
      email: '',
      active: true,
      createdAt: DateTime(2026),
      employeeId: id,
      department: 'IT',
      statusDisplay: 'Aktif',
      skills: const [],
    );
    final bytes = TeguranExcelExport.build(
      employees: [employee('1', 'Andi'), employee('2', 'Budi')],
      warnings: [
        TeguranData(
          id: 10,
          userId: '1',
          userName: 'Andi',
          level: 'SP1',
          judul: 'Terlambat',
          tanggal: DateTime(2026, 12, 1),
          noSurat: '001/SP1',
          createdAt: DateTime(2026, 12, 1),
        ),
      ],
      generatedAt: DateTime(2026, 12, 14),
    );

    expect(bytes, isNotNull);
    final workbook = ex.Excel.decodeBytes(bytes!);
    expect(
      workbook.sheets.keys,
      containsAll(['Ringkasan Karyawan', 'Daftar Teguran']),
    );
    expect(workbook.sheets.keys, hasLength(2));
    ex.CellValue? cell(String sheet, String address) =>
        workbook[sheet].cell(ex.CellIndex.indexByString(address)).value;
    expect(cell('Ringkasan Karyawan', 'B5').toString(), contains('Andi'));
    expect(cell('Ringkasan Karyawan', 'H5').toString(), contains('1'));
    expect(cell('Ringkasan Karyawan', 'B6').toString(), contains('Budi'));
    expect(cell('Ringkasan Karyawan', 'F6').toString(), contains('0'));
    expect(cell('Daftar Teguran', 'I5').toString(), contains('Terlambat'));
  });
}
