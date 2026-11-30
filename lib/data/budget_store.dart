import 'package:sqflite/sqflite.dart';
import '../budget/budget_model.dart';
import '../finance/expense_catalog.dart';
import 'offline_store.dart';

extension BudgetStore on OfflineStore {
  Future<List<Map<String, Object?>>> contractBudgets(
      int companyId, int contractId) async {
    return db.rawQuery('''
      SELECT b.*,
        COALESCE((
          SELECT SUM(e.amount_rial)
          FROM expenses e
          WHERE e.contract_id=b.contract_id
            AND e.expense_date BETWEEN b.period_start AND b.period_end
            AND (b.category_code='ALL' OR e.category_code=b.category_code)
        ),0) AS actual_rial,
        COALESCE((
          SELECT SUM(a.amount_rial)
          FROM expense_payment_allocations a
          JOIN expenses e ON e.id=a.expense_id
          WHERE e.contract_id=b.contract_id
            AND e.expense_date BETWEEN b.period_start AND b.period_end
            AND (b.category_code='ALL' OR e.category_code=b.category_code)
        ),0) AS paid_rial
      FROM contract_budgets b
      WHERE b.company_id=? AND b.contract_id=?
      ORDER BY b.period_start DESC,b.id DESC
    ''', [companyId, contractId]);
  }

  Future<int> addContractBudget(
    int companyId,
    int contractId, {
    required String title,
    required String categoryCode,
    required int budgetRial,
    required String periodStart,
    required String periodEnd,
    String? note,
  }) async {
    final problem = validateBudget(
      title: title,
      categoryCode: categoryCode,
      budgetRial: budgetRial,
      periodStart: periodStart,
      periodEnd: periodEnd,
    );
    if (problem != null) throw ArgumentError(problem);
    if (categoryCode != budgetCategoryAll &&
        expenseCategoryByCode(categoryCode) == null) {
      throw ArgumentError('دسته هزینه در فهرست سیستم وجود ندارد.');
    }
    final contract = await db.query('contracts',
        columns: ['id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId],
        limit: 1);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final overlapping = await db.query(
      'contract_budgets',
      columns: ['id'],
      where: 'company_id=? AND contract_id=? AND category_code=? '
          "AND status != 'CANCELLED' AND NOT(period_end < ? OR period_start > ?)",
      whereArgs: [companyId, contractId, categoryCode, periodStart, periodEnd],
      limit: 1,
    );
    if (overlapping.isNotEmpty) {
      throw ArgumentError('بازه این سرفصل با بودجه ثبت‌شده دیگری هم‌پوشانی دارد.');
    }
    try {
      return await db.insert('contract_budgets', {
        'company_id': companyId,
        'contract_id': contractId,
        'title': title.trim(),
        'category_code': categoryCode,
        'budget_rial': budgetRial,
        'period_start': periodStart,
        'period_end': periodEnd,
        'note': note?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('برای همین دسته و بازه زمانی بودجه ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<void> approveContractBudget(int companyId, int budgetId) async {
    final count = await db.update(
      'contract_budgets',
      {'status': 'APPROVED', 'approved_at': DateTime.now().toIso8601String()},
      where: 'id=? AND company_id=? AND status=?',
      whereArgs: [budgetId, companyId, 'DRAFT'],
    );
    if (count != 1) throw StateError('بودجه پیش‌نویس قابل تأیید پیدا نشد.');
  }

  Future<void> closeContractBudget(int companyId, int budgetId) async {
    final count = await db.update(
      'contract_budgets',
      {'status': 'CLOSED'},
      where: 'id=? AND company_id=? AND status=?',
      whereArgs: [budgetId, companyId, 'APPROVED'],
    );
    if (count != 1) throw StateError('بودجه مصوب قابل بستن پیدا نشد.');
  }

  Future<void> cancelContractBudget(int companyId, int budgetId) async {
    final count = await db.update(
      'contract_budgets',
      {'status': 'CANCELLED'},
      where: 'id=? AND company_id=? AND status=?',
      whereArgs: [budgetId, companyId, 'DRAFT'],
    );
    if (count != 1) throw StateError('فقط بودجه پیش‌نویس قابل لغو است.');
  }

  Future<List<Map<String, Object?>>> contractBudgetEvents(
      int companyId, int budgetId) async {
    return db.rawQuery('''
      SELECT e.* FROM contract_budget_events e
      JOIN contract_budgets b ON b.id=e.budget_id
      WHERE b.company_id=? AND b.id=?
      ORDER BY e.id
    ''', [companyId, budgetId]);
  }
}
