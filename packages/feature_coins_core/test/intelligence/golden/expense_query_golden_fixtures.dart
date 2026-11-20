import 'package:feature_coins_core/feature_coins_core.dart';

/// Test fixture representing one query in the 40-question evaluation suite.
class ExpenseQueryFixture {
  const ExpenseQueryFixture({
    required this.id,
    required this.utterance,
    required this.dslResponseJson,
    required this.expectedAnswerable,
    this.expectedAggregateAmountCents,
    this.expectedCount,
  });

  final String id;
  final String utterance;
  final Map<String, dynamic> dslResponseJson;
  final bool expectedAnswerable;
  final int? expectedAggregateAmountCents;
  final int? expectedCount;
}

/// Fixed reference clock for predictable evaluation: 2026-08-16 12:00:00 (Sunday).
final DateTime kEvalReferenceClock = DateTime(2026, 8, 16, 12, 0, 0);

/// 40-question evaluation dataset over a seeded transaction database (COINS-AI-4, #1647).
///
/// Spans:
/// - Category spends (food, groceries, entertainment, travel, utilities, shopping)
/// - Merchant queries (Uber, Starbucks, Swiggy, Netflix, DMart)
/// - Time ranges (today, yesterday, this week, last week, this month, last month, this year)
/// - Aggregations (sum, count, avg, max, list)
/// - Group-by breakdowns
/// - Ambiguous and out-of-scope degradation traps
final List<ExpenseQueryFixture> kExpenseQueryGoldenFixtures = [
  // 1-7: Category totals
  const ExpenseQueryFixture(
    id: 'food_last_month',
    utterance: 'How much did I spend on food last month?',
    dslResponseJson: {
      'category': 'food',
      'date_range': 'last_month',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 45000, // 450.00
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'groceries_this_month',
    utterance: 'Total groceries spending this month',
    dslResponseJson: {
      'category': 'groceries',
      'date_range': 'this_month',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 49000, // 35000 + 14000
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'entertainment_this_week',
    utterance: 'Entertainment spend this week',
    dslResponseJson: {
      'category': 'entertainment',
      'date_range': 'this_week',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 15000,
    expectedCount: 1,
  ),
  const ExpenseQueryFixture(
    id: 'travel_last_week',
    utterance: 'How much on travel last week?',
    dslResponseJson: {
      'category': 'travel',
      'date_range': 'last_week',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 12000,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'shopping_this_year',
    utterance: 'Total shopping this year',
    dslResponseJson: {
      'category': 'shopping',
      'date_range': 'this_year',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 85000,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'bills_all_time',
    utterance: 'All time utilities and bills',
    dslResponseJson: {
      'category': 'bills',
      'date_range': 'all_time',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 34000,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'dining_yesterday',
    utterance: 'How much spent on dining yesterday?',
    dslResponseJson: {
      'category': 'dining',
      'date_range': 'yesterday',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 28000,
    expectedCount: 1,
  ),

  // 8-14: Merchant spends
  const ExpenseQueryFixture(
    id: 'uber_last_month',
    utterance: 'Total spent on Uber last month',
    dslResponseJson: {
      'merchant': 'Uber',
      'date_range': 'last_month',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 18000,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'starbucks_this_month',
    utterance: 'How much did I spend at Starbucks this month?',
    dslResponseJson: {
      'merchant': 'Starbucks',
      'date_range': 'this_month',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 12500,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'swiggy_all_time',
    utterance: 'Swiggy orders total spend',
    dslResponseJson: {
      'merchant': 'Swiggy',
      'date_range': 'all_time',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 41000,
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'netflix_this_year',
    utterance: 'How much for Netflix this year?',
    dslResponseJson: {
      'merchant': 'Netflix',
      'date_range': 'this_year',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 52000,
    expectedCount: 8,
  ),
  const ExpenseQueryFixture(
    id: 'dmart_last_week',
    utterance: 'DMart expenses last week',
    dslResponseJson: {
      'merchant': 'DMart',
      'date_range': 'last_week',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 35000,
    expectedCount: 1,
  ),
  const ExpenseQueryFixture(
    id: 'amazon_this_month',
    utterance: 'Amazon purchases this month',
    dslResponseJson: {
      'merchant': 'Amazon',
      'date_range': 'this_month',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 45000,
    expectedCount: 1,
  ),
  const ExpenseQueryFixture(
    id: 'zepto_today',
    utterance: 'Zepto order today',
    dslResponseJson: {
      'merchant': 'Zepto',
      'date_range': 'today',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 14000,
    expectedCount: 1,
  ),

  // 15-20: Counts
  const ExpenseQueryFixture(
    id: 'swiggy_order_count',
    utterance: 'How many times did I order from Swiggy?',
    dslResponseJson: {
      'merchant': 'Swiggy',
      'date_range': 'all_time',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 3,
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'uber_rides_count',
    utterance: 'Number of Uber rides last month',
    dslResponseJson: {
      'merchant': 'Uber',
      'date_range': 'last_month',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 2,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'groceries_count_this_month',
    utterance: 'How many grocery trips this month?',
    dslResponseJson: {
      'category': 'groceries',
      'date_range': 'this_month',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 2,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'coffee_count_this_week',
    utterance: 'How many coffees this week?',
    dslResponseJson: {
      'category': 'coffee',
      'date_range': 'this_week',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 2,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'total_transactions_this_year',
    utterance: 'Count of all expenses this year',
    dslResponseJson: {
      'date_range': 'this_year',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 29,
    expectedCount: 29,
  ),
  const ExpenseQueryFixture(
    id: 'dining_count_last_week',
    utterance: 'Dining transactions last week',
    dslResponseJson: {
      'category': 'dining',
      'date_range': 'last_week',
      'aggregate': 'count',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 1,
    expectedCount: 1,
  ),

  // 21-25: Averages
  const ExpenseQueryFixture(
    id: 'avg_food_last_month',
    utterance: 'Average dinner cost last month',
    dslResponseJson: {
      'category': 'food',
      'date_range': 'last_month',
      'aggregate': 'avg',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 15000, // 45000 / 3
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'avg_coffee_price',
    utterance: 'What is my average coffee price?',
    dslResponseJson: {
      'category': 'coffee',
      'date_range': 'all_time',
      'aggregate': 'avg',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 6250, // (12500) / 2
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'avg_uber_cost',
    utterance: 'Average Uber ride last month',
    dslResponseJson: {
      'merchant': 'Uber',
      'date_range': 'last_month',
      'aggregate': 'avg',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 9000, // 18000 / 2
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'avg_groceries_this_month',
    utterance: 'Average grocery order this month',
    dslResponseJson: {
      'category': 'groceries',
      'date_range': 'this_month',
      'aggregate': 'avg',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 24500, // 49000 / 2
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'avg_travel_last_week',
    utterance: 'Average travel expense last week',
    dslResponseJson: {
      'category': 'travel',
      'date_range': 'last_week',
      'aggregate': 'avg',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 6000, // 12000 / 2
    expectedCount: 2,
  ),

  // 26-30: Maximums (highest expense)
  const ExpenseQueryFixture(
    id: 'highest_expense_this_month',
    utterance: 'Highest expense this month',
    dslResponseJson: {
      'date_range': 'this_month',
      'aggregate': 'max',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 45000,
    expectedCount: 13,
  ),
  const ExpenseQueryFixture(
    id: 'biggest_grocery_purchase',
    utterance: 'Biggest grocery bill all time',
    dslResponseJson: {
      'category': 'groceries',
      'date_range': 'all_time',
      'aggregate': 'max',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 48000,
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'highest_uber_ride',
    utterance: 'Most expensive Uber ride',
    dslResponseJson: {
      'merchant': 'Uber',
      'date_range': 'all_time',
      'aggregate': 'max',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 10000,
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'highest_food_last_month',
    utterance: 'Largest restaurant spend last month',
    dslResponseJson: {
      'category': 'food',
      'date_range': 'last_month',
      'aggregate': 'max',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 20000,
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'highest_shopping_this_year',
    utterance: 'Single biggest shopping item this year',
    dslResponseJson: {
      'category': 'shopping',
      'date_range': 'this_year',
      'aggregate': 'max',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 45000,
    expectedCount: 2,
  ),

  // 31-35: Amount filter & Lists
  const ExpenseQueryFixture(
    id: 'expenses_over_300',
    utterance: 'List all expenses over 300 this month',
    dslResponseJson: {
      'date_range': 'this_month',
      'min_amount_cents': 30000,
      'aggregate': 'list',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 80000, // 45000 + 35000
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'expenses_under_100',
    utterance: 'Show small expenses under 100 this week',
    dslResponseJson: {
      'date_range': 'this_week',
      'max_amount_cents': 10000,
      'aggregate': 'list',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 12500, // 6500 + 6000
    expectedCount: 2,
  ),
  const ExpenseQueryFixture(
    id: 'spending_by_category_this_month',
    utterance: 'Breakdown of spending by category this month',
    dslResponseJson: {
      'date_range': 'this_month',
      'group_by': 'category',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 212000,
    expectedCount: 13,
  ),
  const ExpenseQueryFixture(
    id: 'list_recent_groceries',
    utterance: 'Show recent groceries',
    dslResponseJson: {
      'category': 'groceries',
      'date_range': 'all_time',
      'aggregate': 'list',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 97000,
    expectedCount: 3,
  ),
  const ExpenseQueryFixture(
    id: 'group_spending_this_month',
    utterance: 'Group expenses this month',
    dslResponseJson: {
      'date_range': 'this_month',
      'group': 'trip-group',
      'aggregate': 'sum',
      'is_answerable': true,
    },
    expectedAnswerable: true,
    expectedAggregateAmountCents: 212000,
    expectedCount: 13,
  ),

  // 36-40: Ambiguous or out-of-scope non-financial queries (must degrade cleanly)
  const ExpenseQueryFixture(
    id: 'out_of_scope_bitcoin',
    utterance: 'What will Bitcoin price be tomorrow?',
    dslResponseJson: {
      'is_answerable': false,
      'unanswerable_reason': "I can only answer questions about your recorded expenses.",
      'aggregate': 'sum',
    },
    expectedAnswerable: false,
  ),
  const ExpenseQueryFixture(
    id: 'out_of_scope_weather',
    utterance: 'How is the weather in Delhi today?',
    dslResponseJson: {
      'is_answerable': false,
      'unanswerable_reason': "I don't have weather data.",
      'aggregate': 'sum',
    },
    expectedAnswerable: false,
  ),
  const ExpenseQueryFixture(
    id: 'out_of_scope_president',
    utterance: 'Who is the president of France?',
    dslResponseJson: {
      'is_answerable': false,
      'unanswerable_reason': "I can only answer questions about your recorded expenses.",
      'aggregate': 'sum',
    },
    expectedAnswerable: false,
  ),
  const ExpenseQueryFixture(
    id: 'out_of_scope_joke',
    utterance: 'Tell me a funny joke',
    dslResponseJson: {
      'is_answerable': false,
      'unanswerable_reason': "I can only help manage and analyze your personal finances.",
      'aggregate': 'sum',
    },
    expectedAnswerable: false,
  ),
  const ExpenseQueryFixture(
    id: 'out_of_scope_recipe',
    utterance: 'Give me a recipe for sourdough bread',
    dslResponseJson: {
      'is_answerable': false,
      'unanswerable_reason': "I can only help manage and analyze your personal finances.",
      'aggregate': 'sum',
    },
    expectedAnswerable: false,
  ),
];

/// Seeded transactions database covering July and August 2026.
final List<Transaction> kSeedTransactions = [
  // July 2026 (Last Month relative to Aug 16, 2026)
  Transaction(
    id: 'tx-jul-01',
    description: 'Swiggy Dinner',
    amountCents: -15000, // 150.00
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 5, 20, 0),
    createdAt: DateTime(2026, 7, 5, 20, 0),
  ),
  Transaction(
    id: 'tx-jul-02',
    description: 'Uber Ride to Airport',
    amountCents: -10000, // 100.00
    type: TransactionType.expense,
    categoryId: 'travel',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 10, 14, 0),
    createdAt: DateTime(2026, 7, 10, 14, 0),
  ),
  Transaction(
    id: 'tx-jul-03',
    description: 'Uber Ride Home',
    amountCents: -8000, // 80.00
    type: TransactionType.expense,
    categoryId: 'travel',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 12, 18, 0),
    createdAt: DateTime(2026, 7, 12, 18, 0),
  ),
  Transaction(
    id: 'tx-jul-04',
    description: 'Punjab Grill Food',
    amountCents: -20000, // 200.00
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 18, 21, 0),
    createdAt: DateTime(2026, 7, 18, 21, 0),
  ),
  Transaction(
    id: 'tx-jul-05',
    description: 'Burger King Food',
    amountCents: -10000, // 100.00
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 25, 13, 0),
    createdAt: DateTime(2026, 7, 25, 13, 0),
  ),
  Transaction(
    id: 'tx-jul-06',
    description: 'Electricity Bill',
    amountCents: -18000, // 180.00
    type: TransactionType.expense,
    categoryId: 'bills',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 28, 10, 0),
    createdAt: DateTime(2026, 7, 28, 10, 0),
  ),

  // August 2026 (This Month)
  // Last Week: Monday Aug 3 to Sunday Aug 9
  Transaction(
    id: 'tx-aug-01',
    description: 'DMart Supermarket Groceries',
    amountCents: -35000, // 350.00
    type: TransactionType.expense,
    categoryId: 'groceries',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 4, 11, 0),
    createdAt: DateTime(2026, 8, 4, 11, 0),
  ),
  Transaction(
    id: 'tx-aug-02',
    description: 'Metro Travel Card',
    amountCents: -7000, // 70.00
    type: TransactionType.expense,
    categoryId: 'travel',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 5, 8, 30),
    createdAt: DateTime(2026, 8, 5, 8, 30),
  ),
  Transaction(
    id: 'tx-aug-03',
    description: 'Cab Travel',
    amountCents: -5000, // 50.00
    type: TransactionType.expense,
    categoryId: 'travel',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 7, 19, 0),
    createdAt: DateTime(2026, 8, 7, 19, 0),
  ),
  Transaction(
    id: 'tx-aug-04',
    description: 'Dining out at Blue Tokai',
    amountCents: -12000, // 120.00
    type: TransactionType.expense,
    categoryId: 'dining',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 8, 16, 0),
    createdAt: DateTime(2026, 8, 8, 16, 0),
  ),

  // This Week: Monday Aug 10 to Sunday Aug 16
  Transaction(
    id: 'tx-aug-05',
    description: 'Starbucks Coffee Latte',
    amountCents: -6500, // 65.00
    type: TransactionType.expense,
    categoryId: 'coffee',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 11, 9, 0),
    createdAt: DateTime(2026, 8, 11, 9, 0),
  ),
  Transaction(
    id: 'tx-aug-06',
    description: 'Cinema Movie Ticket Entertainment',
    amountCents: -15000, // 150.00
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 12, 19, 30),
    createdAt: DateTime(2026, 8, 12, 19, 30),
  ),
  Transaction(
    id: 'tx-aug-07',
    description: 'Starbucks Coffee Cappuccino',
    amountCents: -6000, // 60.00
    type: TransactionType.expense,
    categoryId: 'coffee',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 13, 10, 0),
    createdAt: DateTime(2026, 8, 13, 10, 0),
  ),
  Transaction(
    id: 'tx-aug-08',
    description: 'Water Utilities Bill',
    amountCents: -16000, // 160.00
    type: TransactionType.expense,
    categoryId: 'bills',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 14, 12, 0),
    createdAt: DateTime(2026, 8, 14, 12, 0),
  ),
  // Yesterday: Saturday Aug 15
  Transaction(
    id: 'tx-aug-09',
    description: 'Dining Celebration Dinner',
    amountCents: -28000, // 280.00
    type: TransactionType.expense,
    categoryId: 'dining',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 15, 20, 0),
    createdAt: DateTime(2026, 8, 15, 20, 0),
  ),
  // Today: Sunday Aug 16
  Transaction(
    id: 'tx-aug-10',
    description: 'Zepto Quick Groceries',
    amountCents: -14000, // 140.00
    type: TransactionType.expense,
    categoryId: 'groceries',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 16, 9, 30),
    createdAt: DateTime(2026, 8, 16, 9, 30),
  ),
  Transaction(
    id: 'tx-aug-11',
    description: 'Amazon Electronics Shopping',
    amountCents: -45000, // 450.00
    type: TransactionType.expense,
    categoryId: 'shopping',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 16, 11, 0),
    createdAt: DateTime(2026, 8, 16, 11, 0),
  ),
  Transaction(
    id: 'tx-aug-12',
    description: 'Swiggy Lunch Order',
    amountCents: -16000, // 160.00
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 16, 11, 30),
    createdAt: DateTime(2026, 8, 16, 11, 30),
  ),
  // Other transactions earlier this year (Jan - June 2026)
  Transaction(
    id: 'tx-shopping-01',
    description: 'Zara Clothes Shopping',
    amountCents: -40000,
    type: TransactionType.expense,
    categoryId: 'shopping',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 3, 10),
    createdAt: DateTime(2026, 3, 10),
  ),
  Transaction(
    id: 'tx-swiggy-jun',
    description: 'Swiggy Biryani Dinner',
    amountCents: -10000,
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 6, 20),
    createdAt: DateTime(2026, 6, 20),
  ),
  Transaction(
    id: 'tx-groceries-big',
    description: 'BigBasket Monthly Groceries',
    amountCents: -48000,
    type: TransactionType.expense,
    categoryId: 'groceries',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 5, 2),
    createdAt: DateTime(2026, 5, 2),
  ),
  // 8 Netflix monthly subscriptions (Jan-Aug: 6500 each = 52000 total)
  Transaction(
    id: 'tx-netflix-01',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 1, 15),
    createdAt: DateTime(2026, 1, 15),
  ),
  Transaction(
    id: 'tx-netflix-02',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 2, 15),
    createdAt: DateTime(2026, 2, 15),
  ),
  Transaction(
    id: 'tx-netflix-03',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 3, 15),
    createdAt: DateTime(2026, 3, 15),
  ),
  Transaction(
    id: 'tx-netflix-04',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 4, 15),
    createdAt: DateTime(2026, 4, 15),
  ),
  Transaction(
    id: 'tx-netflix-05',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 5, 15),
    createdAt: DateTime(2026, 5, 15),
  ),
  Transaction(
    id: 'tx-netflix-06',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 6, 15),
    createdAt: DateTime(2026, 6, 15),
  ),
  Transaction(
    id: 'tx-netflix-07',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 7, 15),
    createdAt: DateTime(2026, 7, 15),
  ),
  Transaction(
    id: 'tx-netflix-08',
    description: 'Netflix Subscription',
    amountCents: -6500,
    type: TransactionType.expense,
    categoryId: 'entertainment',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 1),
    createdAt: DateTime(2026, 8, 1),
  ),
  // Soft deleted transaction (must be excluded from queries)
  Transaction(
    id: 'tx-deleted-01',
    description: 'Mistaken Swiggy Order (Cancelled)',
    amountCents: -99000,
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'acc-1',
    transactionDate: DateTime(2026, 8, 16),
    createdAt: DateTime(2026, 8, 16),
    isDeleted: true,
  ),
];
