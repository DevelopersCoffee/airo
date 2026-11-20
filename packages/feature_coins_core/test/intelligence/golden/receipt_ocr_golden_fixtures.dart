import 'package:feature_coins_core/feature_coins_core.dart';

/// Test fixture representing a receipt OCR test case.
class ReceiptFixture {
  const ReceiptFixture({
    required this.id,
    required this.description,
    required this.ocrText,
    required this.expectedReceipt,
    required this.llmResponseJson,
  });

  final String id;
  final String description;
  final String ocrText;
  final ExtractedReceipt expectedReceipt;
  final Map<String, dynamic> llmResponseJson;
}

/// Collection of 11 receipt OCR test fixtures:
/// 1. #257 Urban Company multi-page invoice
/// 2-11. 10 messy photo receipts with crumpled paper, faded thermal ink,
///        separated tables, and OCR character corruption.
final List<ReceiptFixture> kReceiptGoldenFixtures = [
  // 1. #257 Urban Company multi-page invoice
  ReceiptFixture(
    id: 'urban_company_invoice',
    description: 'Urban Company invoice with separated table columns and GST',
    ocrText: '''
Urban Company Limited
TAX INVOICE
Invoice no: UCIC260010284981
Customer Name: Uday Chauhan
Items:
Convenience and Platform Fee - Plumber
SAC: 999799
Taxable Value: Rs. 7.63
IGST @18%: Rs. 1.37
TOTAL AMOUNT: Rs. 9.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Urban Company',
      totalAmountCents: 900,
      taxCents: 137,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(
          name: 'Convenience and Platform Fee - Plumber',
          amountCents: 763,
          quantity: 1,
          unitPriceCents: 763,
          category: 'services',
        ),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Urban Company',
      'total_amount_cents': 900,
      'tax_cents': 137,
      'tip_cents': 0,
      'items': [
        {
          'name': 'Convenience and Platform Fee - Plumber',
          'amount_cents': 763,
          'quantity': 1,
          'unit_price_cents': 763,
          'category': 'services',
        },
      ],
    },
  ),

  // 2. Messy cafe bill with split taxes
  ReceiptFixture(
    id: 'messy_cafe_bill',
    description: 'Cafe bill with handwritten notes and CGST/SGST lines',
    ocrText: '''
BLUE TOKAI COFFEE ROASTERS
Order #BT-90214
Table 4
1x Flat White                     260.00
1x Almond Croissant               210.00
Sub Total:                        470.00
CGST 2.5%:                         11.75
SGST 2.5%:                         11.75
Round off:                          0.50
Total Payable:                    494.00
Thank you for visiting!
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Blue Tokai Coffee Roasters',
      totalAmountCents: 49400,
      taxCents: 2400,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(
          name: 'Flat White',
          amountCents: 26000,
          quantity: 1,
          unitPriceCents: 26000,
          category: 'dining',
        ),
        ExtractedReceiptItem(
          name: 'Almond Croissant',
          amountCents: 21000,
          quantity: 1,
          unitPriceCents: 21000,
          category: 'dining',
        ),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Blue Tokai Coffee Roasters',
      'total_amount_cents': 49400,
      'tax_cents': 2400,
      'tip_cents': 0,
      'items': [
        {
          'name': 'Flat White',
          'amount_cents': 26000,
          'quantity': 1,
          'unit_price_cents': 26000,
          'category': 'dining',
        },
        {
          'name': 'Almond Croissant',
          'amount_cents': 21000,
          'quantity': 1,
          'unit_price_cents': 21000,
          'category': 'dining',
        },
      ],
    },
  ),

  // 3. Restaurant bill with tip and service charge
  ReceiptFixture(
    id: 'restaurant_cgst_sgst',
    description: 'Fine dining bill with food items, service charge, and tip',
    ocrText: '''
Punjab Grill - Pune
Dine-In Invoice #PG-882
Tandoori Paneer Tikka             420.00
Butter Naan (2 pcs)               180.00
Dal Makhani                       380.00
Service Charge 5%                  49.00
GST @ 5%                           49.00
Discretionary Tip                 100.00
GRAND TOTAL                      1178.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Punjab Grill',
      totalAmountCents: 117800,
      taxCents: 9800,
      tipCents: 10000,
      items: [
        ExtractedReceiptItem(
          name: 'Tandoori Paneer Tikka',
          amountCents: 42000,
          quantity: 1,
          unitPriceCents: 42000,
        ),
        ExtractedReceiptItem(
          name: 'Butter Naan',
          amountCents: 18000,
          quantity: 2,
          unitPriceCents: 9000,
        ),
        ExtractedReceiptItem(
          name: 'Dal Makhani',
          amountCents: 38000,
          quantity: 1,
          unitPriceCents: 38000,
        ),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Punjab Grill',
      'total_amount_cents': 117800,
      'tax_cents': 9800,
      'tip_cents': 10000,
      'items': [
        {
          'name': 'Tandoori Paneer Tikka',
          'amount_cents': 42000,
          'quantity': 1,
          'unit_price_cents': 42000,
        },
        {
          'name': 'Butter Naan',
          'amount_cents': 18000,
          'quantity': 2,
          'unit_price_cents': 9000,
        },
        {
          'name': 'Dal Makhani',
          'amount_cents': 38000,
          'quantity': 1,
          'unit_price_cents': 38000,
        },
      ],
    },
  ),

  // 4. Faded thermal grocery receipt with OCR symbol errors
  ReceiptFixture(
    id: 'faded_thermal_grocery',
    description: 'Thermal grocery receipt with corrupted rupee symbols and OCR misreads',
    ocrText: '''
ZEPTO QUICK COMMERCE
Delivered in 8 mins
Item details:
l x Amul Taaza Milk 500ml
Z58.00
lx Harvest Gold Sourdough
T95.00
2 x Farm Fresh Eggs 6pk
F85.00
Delivery Fee: FREE
Handling: 15.00
Grand Total: 253.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Zepto',
      totalAmountCents: 25300,
      taxCents: 1500,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(
          name: 'Amul Taaza Milk 500ml',
          amountCents: 5800,
          quantity: 1,
          unitPriceCents: 5800,
        ),
        ExtractedReceiptItem(
          name: 'Harvest Gold Sourdough',
          amountCents: 9500,
          quantity: 1,
          unitPriceCents: 9500,
        ),
        ExtractedReceiptItem(
          name: 'Farm Fresh Eggs 6pk',
          amountCents: 8500,
          quantity: 2,
          unitPriceCents: 4250,
        ),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Zepto',
      'total_amount_cents': 25300,
      'tax_cents': 1500,
      'tip_cents': 0,
      'items': [
        {
          'name': 'Amul Taaza Milk 500ml',
          'amount_cents': 5800,
          'quantity': 1,
          'unit_price_cents': 5800,
        },
        {
          'name': 'Harvest Gold Sourdough',
          'amount_cents': 9500,
          'quantity': 1,
          'unit_price_cents': 9500,
        },
        {
          'name': 'Farm Fresh Eggs 6pk',
          'amount_cents': 8500,
          'quantity': 2,
          'unit_price_cents': 4250,
        },
      ],
    },
  ),

  // 5. Crumpled artisan bakery slip
  ReceiptFixture(
    id: 'crumpled_bakery_slip',
    description: 'Bakery slip with multiple baked items and rounded sum',
    ocrText: '''
THE FLOUR WORKS BAKERY
Invoice #FW-409
Blueberry Cream Muffin            180.00
Artisan Sourdough Loaf            220.00
Iced Vanilla Latte                240.00
TOTAL:                            640.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'The Flour Works Bakery',
      totalAmountCents: 64000,
      taxCents: 0,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(name: 'Blueberry Cream Muffin', amountCents: 18000),
        ExtractedReceiptItem(name: 'Artisan Sourdough Loaf', amountCents: 22000),
        ExtractedReceiptItem(name: 'Iced Vanilla Latte', amountCents: 24000),
      ],
    ),
    llmResponseJson: {
      'merchant': 'The Flour Works Bakery',
      'total_amount_cents': 64000,
      'tax_cents': 0,
      'tip_cents': 0,
      'items': [
        {'name': 'Blueberry Cream Muffin', 'amount_cents': 18000},
        {'name': 'Artisan Sourdough Loaf', 'amount_cents': 22000},
        {'name': 'Iced Vanilla Latte', 'amount_cents': 24000},
      ],
    },
  ),

  // 6. Pharmacy invoice with discounts and taxes
  ReceiptFixture(
    id: 'pharmacy_invoice',
    description: 'Pharmacy bill with medicines, discount deducted, and tax',
    ocrText: '''
APOLLO PHARMACY
Cash Memo #AP-11029
Paracetamol 650mg 10s              35.00
Honitus Cough Syrup               120.00
Sterile Bandage Pack               45.00
Subtotal:                         200.00
Discount:                         -10.00
GST @ 12%:                         18.00
Net Total:                        208.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Apollo Pharmacy',
      totalAmountCents: 20800,
      taxCents: 800,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(name: 'Paracetamol 650mg 10s', amountCents: 3500),
        ExtractedReceiptItem(name: 'Honitus Cough Syrup', amountCents: 12000),
        ExtractedReceiptItem(name: 'Sterile Bandage Pack', amountCents: 4500),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Apollo Pharmacy',
      'total_amount_cents': 20800,
      'tax_cents': 800,
      'tip_cents': 0,
      'items': [
        {'name': 'Paracetamol 650mg 10s', 'amount_cents': 3500},
        {'name': 'Honitus Cough Syrup', 'amount_cents': 12000},
        {'name': 'Sterile Bandage Pack', 'amount_cents': 4500},
      ],
    },
  ),

  // 7. Fast food diner receipt with combo packs
  ReceiptFixture(
    id: 'fast_food_diner',
    description: 'Burger joint receipt with sides and extra dips',
    ocrText: '''
SHAKE & BURGER CO.
Register 2 - Order #331
Double Smash Burger               350.00
Crispy Truffle Fries              160.00
Fountain Coke Zero                 90.00
Garlic Herb Mayo Dip               40.00
Tax:                               20.00
Total Amount:                     660.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Shake & Burger Co',
      totalAmountCents: 66000,
      taxCents: 2000,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(name: 'Double Smash Burger', amountCents: 35000),
        ExtractedReceiptItem(name: 'Crispy Truffle Fries', amountCents: 16000),
        ExtractedReceiptItem(name: 'Fountain Coke Zero', amountCents: 9000),
        ExtractedReceiptItem(name: 'Garlic Herb Mayo Dip', amountCents: 4000),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Shake & Burger Co',
      'total_amount_cents': 66000,
      'tax_cents': 2000,
      'tip_cents': 0,
      'items': [
        {'name': 'Double Smash Burger', 'amount_cents': 35000},
        {'name': 'Crispy Truffle Fries', 'amount_cents': 16000},
        {'name': 'Fountain Coke Zero', 'amount_cents': 9000},
        {'name': 'Garlic Herb Mayo Dip', 'amount_cents': 4000},
      ],
    },
  ),

  // 8. Supermarket block layout invoice
  ReceiptFixture(
    id: 'supermarket_block_layout',
    description: 'Supermarket checkout receipt with itemized goods and separate summary',
    ocrText: '''
DMART SUPERMARKET
Cash Counter 09
ITEMS:
Daawat Basmati Rice 5kg           480.00
Figaro Olive Oil 1L               620.00
Twinings Green Tea 100g           240.00
ITEM TOTAL:                      1340.00
VAT / Sales Tax:                   60.00
FINAL BILL AMOUNT:               1400.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'DMart',
      totalAmountCents: 140000,
      taxCents: 6000,
      tipCents: 0,
      items: [
        ExtractedReceiptItem(name: 'Daawat Basmati Rice 5kg', amountCents: 48000),
        ExtractedReceiptItem(name: 'Figaro Olive Oil 1L', amountCents: 62000),
        ExtractedReceiptItem(name: 'Twinings Green Tea 100g', amountCents: 24000),
      ],
    ),
    llmResponseJson: {
      'merchant': 'DMart',
      'total_amount_cents': 140000,
      'tax_cents': 6000,
      'tip_cents': 0,
      'items': [
        {'name': 'Daawat Basmati Rice 5kg', 'amount_cents': 48000},
        {'name': 'Figaro Olive Oil 1L', 'amount_cents': 62000},
        {'name': 'Twinings Green Tea 100g', 'amount_cents': 24000},
      ],
    },
  ),

  // 9. Coffee shop with custom tip
  ReceiptFixture(
    id: 'coffee_shop_with_tip',
    description: 'Coffee shop bill with food and added tip',
    ocrText: '''
THIRD WAVE COFFEE
Store: Baner High Street
1x Cold Brew Concentrate          280.00
1x Walnut Banana Bread            160.00
Subtotal:                         440.00
Staff Gratuity / Tip:              50.00
Amount Paid:                      490.00
''',
    expectedReceipt: const ExtractedReceipt(
      merchant: 'Third Wave Coffee',
      totalAmountCents: 49000,
      tipCents: 5000,
      items: [
        ExtractedReceiptItem(name: 'Cold Brew Concentrate', amountCents: 28000),
        ExtractedReceiptItem(name: 'Walnut Banana Bread', amountCents: 16000),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Third Wave Coffee',
      'total_amount_cents': 49000,
      'tax_cents': 0,
      'tip_cents': 5000,
      'items': [
        {'name': 'Cold Brew Concentrate', 'amount_cents': 28000},
        {'name': 'Walnut Banana Bread', 'amount_cents': 16000},
      ],
    },
  ),

  // 10. Airport bar tab with airport surcharge & taxes
  const ReceiptFixture(
    id: 'airport_bar_tab',
    description: 'Airport lounge and bar bill with high surcharges and taxes',
    ocrText: '''
AIRPORT TRANSIT LOUNGE BAR
Terminal 2 Departure
Craft IPA Pint                    650.00
Loaded Chicken Nachos             450.00
Airport Utility Surcharge         120.00
CGST 5%:                           55.00
SGST 5%:                           55.00
Total Payable:                   1330.00
''',
    expectedReceipt: ExtractedReceipt(
      merchant: 'Airport Transit Lounge Bar',
      totalAmountCents: 133000,
      taxCents: 23000,
      items: [
        ExtractedReceiptItem(name: 'Craft IPA Pint', amountCents: 65000),
        ExtractedReceiptItem(name: 'Loaded Chicken Nachos', amountCents: 45000),
      ],
    ),
    llmResponseJson: {
      'merchant': 'Airport Transit Lounge Bar',
      'total_amount_cents': 133000,
      'tax_cents': 23000,
      'tip_cents': 0,
      'items': [
        {'name': 'Craft IPA Pint', 'amount_cents': 65000},
        {'name': 'Loaded Chicken Nachos', 'amount_cents': 45000},
      ],
    },
  ),

  // 11. Group dinner pizza split
  const ReceiptFixture(
    id: 'group_dinner_split',
    description: 'Shared group dinner receipt for splitting among friends',
    ocrText: '''
JOEY'S PIZZA
Invoice #JP-7741
Large Pepperoni Feast            1100.00
Stuffed Garlic Bread              280.00
2x Cold Drinks 600ml              120.00
Delivery & Packaging               50.00
Tip to Rider                       50.00
TOTAL:                           1600.00
''',
    expectedReceipt: ExtractedReceipt(
      merchant: "Joey's Pizza",
      totalAmountCents: 160000,
      taxCents: 5000,
      tipCents: 5000,
      items: [
        ExtractedReceiptItem(name: 'Large Pepperoni Feast', amountCents: 110000),
        ExtractedReceiptItem(name: 'Stuffed Garlic Bread', amountCents: 28000),
        ExtractedReceiptItem(name: 'Cold Drinks 600ml', amountCents: 12000, quantity: 2),
      ],
    ),
    llmResponseJson: {
      'merchant': "Joey's Pizza",
      'total_amount_cents': 160000,
      'tax_cents': 5000,
      'tip_cents': 5000,
      'items': [
        {'name': 'Large Pepperoni Feast', 'amount_cents': 110000},
        {'name': 'Stuffed Garlic Bread', 'amount_cents': 28000},
        {'name': 'Cold Drinks 600ml', 'amount_cents': 12000, 'quantity': 2},
      ],
    },
  ),
];
