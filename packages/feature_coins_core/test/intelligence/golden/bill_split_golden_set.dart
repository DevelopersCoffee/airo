/// A golden test case for natural language bill splitting.
class BillSplitGoldenCase {
  const BillSplitGoldenCase({
    required this.utterance,
    required this.expectedDescription,
    required this.expectedTotalCents,
    required this.expectedParticipants,
    this.isRecurring = false,
    this.excludesPayer = false,
  });

  final String utterance;
  final String expectedDescription;
  final int expectedTotalCents;
  final List<String> expectedParticipants;
  final bool isRecurring;
  final bool excludesPayer;
}

/// 50-utterance golden set covering:
/// - Standard English splits ("split with...", "paid ... for ...")
/// - Hinglish & multilingual names ("Rahul aur Priya ke saath", "Vikram", "Ananya")
/// - "each" / "per head" phrasings
/// - "except me" / exclusion phrasings
/// - Multi-word merchants and categories
const billSplitGoldenSet = <BillSplitGoldenCase>[
  // 1-10: Standard casual splits
  BillSplitGoldenCase(
    utterance: 'Paid 1200 for dinner, split with Sam and Alex',
    expectedDescription: 'dinner',
    expectedTotalCents: 120000,
    expectedParticipants: ['Sam', 'Alex'],
  ),
  BillSplitGoldenCase(
    utterance: 'Pizza 420 split with Alex',
    expectedDescription: 'Pizza',
    expectedTotalCents: 42000,
    expectedParticipants: ['Alex'],
  ),
  BillSplitGoldenCase(
    utterance: 'Coffee 300 split with Jordan',
    expectedDescription: 'Coffee',
    expectedTotalCents: 30000,
    expectedParticipants: ['Jordan'],
  ),
  BillSplitGoldenCase(
    utterance: 'Sushi 1800 split with Sarah and Mike',
    expectedDescription: 'Sushi',
    expectedTotalCents: 180000,
    expectedParticipants: ['Sarah', 'Mike'],
  ),
  BillSplitGoldenCase(
    utterance: 'Uber 450 split with Taylor',
    expectedDescription: 'Uber',
    expectedTotalCents: 45000,
    expectedParticipants: ['Taylor'],
  ),
  BillSplitGoldenCase(
    utterance: 'Groceries 2400 split with Roommates',
    expectedDescription: 'Groceries',
    expectedTotalCents: 240000,
    expectedParticipants: ['Roommates'],
  ),
  BillSplitGoldenCase(
    utterance: 'Drinks at bar 850 split with Chris and Morgan',
    expectedDescription: 'Drinks at bar',
    expectedTotalCents: 85000,
    expectedParticipants: ['Chris', 'Morgan'],
  ),
  BillSplitGoldenCase(
    utterance: 'Lunch 650 split with David',
    expectedDescription: 'Lunch',
    expectedTotalCents: 65000,
    expectedParticipants: ['David'],
  ),
  BillSplitGoldenCase(
    utterance: 'Gas 1200 split with Emma and Lucas',
    expectedDescription: 'Gas',
    expectedTotalCents: 120000,
    expectedParticipants: ['Emma', 'Lucas'],
  ),
  BillSplitGoldenCase(
    utterance: 'Brunch 980 split with Chloe',
    expectedDescription: 'Brunch',
    expectedTotalCents: 98000,
    expectedParticipants: ['Chloe'],
  ),

  // 11-20: Hinglish & Indian contexts
  BillSplitGoldenCase(
    utterance: 'Chai snacks 250 split with Rahul aur Priya',
    expectedDescription: 'Chai snacks',
    expectedTotalCents: 25000,
    expectedParticipants: ['Rahul', 'Priya'],
  ),
  BillSplitGoldenCase(
    utterance: 'Dinner at Dhaba 1400 split with Vikram and Rohit',
    expectedDescription: 'Dinner at Dhaba',
    expectedTotalCents: 140000,
    expectedParticipants: ['Vikram', 'Rohit'],
  ),
  BillSplitGoldenCase(
    utterance: 'Swiggy order 720 split with Ananya',
    expectedDescription: 'Swiggy order',
    expectedTotalCents: 72000,
    expectedParticipants: ['Ananya'],
  ),
  BillSplitGoldenCase(
    utterance: 'Zomato biryani 950 split with Karan and Sneha',
    expectedDescription: 'Zomato biryani',
    expectedTotalCents: 95000,
    expectedParticipants: ['Karan', 'Sneha'],
  ),
  BillSplitGoldenCase(
    utterance: 'Auto fare 180 split with Pooja',
    expectedDescription: 'Auto fare',
    expectedTotalCents: 18000,
    expectedParticipants: ['Pooja'],
  ),
  BillSplitGoldenCase(
    utterance: 'Blinkit groceries 640 split with Neha',
    expectedDescription: 'Blinkit groceries',
    expectedTotalCents: 64000,
    expectedParticipants: ['Neha'],
  ),
  BillSplitGoldenCase(
    utterance: 'Weekend party 3500 split with Aryan, Kabir, aur Riya',
    expectedDescription: 'Weekend party',
    expectedTotalCents: 350000,
    expectedParticipants: ['Aryan', 'Kabir', 'Riya'],
  ),
  BillSplitGoldenCase(
    utterance: 'Snacks 320 split with Manav and Tanya',
    expectedDescription: 'Snacks',
    expectedTotalCents: 32000,
    expectedParticipants: ['Manav', 'Tanya'],
  ),
  BillSplitGoldenCase(
    utterance: 'Tea stall 120 split with Deepa',
    expectedDescription: 'Tea stall',
    expectedTotalCents: 12000,
    expectedParticipants: ['Deepa'],
  ),
  BillSplitGoldenCase(
    utterance: 'Dinner 2200 split with Varun aur Siddharth',
    expectedDescription: 'Dinner',
    expectedTotalCents: 220000,
    expectedParticipants: ['Varun', 'Siddharth'],
  ),

  // 21-30: Multilingual & International names
  BillSplitGoldenCase(
    utterance: 'Tapas 1600 split with Mateo and Sofia',
    expectedDescription: 'Tapas',
    expectedTotalCents: 160000,
    expectedParticipants: ['Mateo', 'Sofia'],
  ),
  BillSplitGoldenCase(
    utterance: 'Pho dinner 880 split with Linh and Duc',
    expectedDescription: 'Pho dinner',
    expectedTotalCents: 88000,
    expectedParticipants: ['Linh', 'Duc'],
  ),
  BillSplitGoldenCase(
    utterance: 'Bakery 340 split with Jean and Camille',
    expectedDescription: 'Bakery',
    expectedTotalCents: 34000,
    expectedParticipants: ['Jean', 'Camille'],
  ),
  BillSplitGoldenCase(
    utterance: 'Ramen 1100 split with Kenji and Yuki',
    expectedDescription: 'Ramen',
    expectedTotalCents: 110000,
    expectedParticipants: ['Kenji', 'Yuki'],
  ),
  BillSplitGoldenCase(
    utterance: 'Dim sum 1450 split with Wei and Mei',
    expectedDescription: 'Dim sum',
    expectedTotalCents: 145000,
    expectedParticipants: ['Wei', 'Mei'],
  ),
  BillSplitGoldenCase(
    utterance: 'Shawarma 520 split with Omar and Tariq',
    expectedDescription: 'Shawarma',
    expectedTotalCents: 52000,
    expectedParticipants: ['Omar', 'Tariq'],
  ),
  BillSplitGoldenCase(
    utterance: 'Gelato 280 split with Luca and Giulia',
    expectedDescription: 'Gelato',
    expectedTotalCents: 28000,
    expectedParticipants: ['Luca', 'Giulia'],
  ),
  BillSplitGoldenCase(
    utterance: 'Curry night 1300 split with Fatima and Ali',
    expectedDescription: 'Curry night',
    expectedTotalCents: 130000,
    expectedParticipants: ['Fatima', 'Ali'],
  ),
  BillSplitGoldenCase(
    utterance: 'Pizzas 1750 split with Carlos and Diego',
    expectedDescription: 'Pizzas',
    expectedTotalCents: 175000,
    expectedParticipants: ['Carlos', 'Diego'],
  ),
  BillSplitGoldenCase(
    utterance: 'Breakfast 620 split with Lars and Freja',
    expectedDescription: 'Breakfast',
    expectedTotalCents: 62000,
    expectedParticipants: ['Lars', 'Freja'],
  ),

  // 31-40: "Between", "with ... and me", and multi-person splits
  BillSplitGoldenCase(
    utterance: 'Split 900 between me and John',
    expectedDescription: 'Expense',
    expectedTotalCents: 90000,
    expectedParticipants: ['John'],
  ),
  BillSplitGoldenCase(
    utterance: 'Taxi 400 split between Alice and Bob',
    expectedDescription: 'Taxi',
    expectedTotalCents: 40000,
    expectedParticipants: ['Alice', 'Bob'],
  ),
  BillSplitGoldenCase(
    utterance: 'Bowling 1500 split with Dan, Leo, and Nate',
    expectedDescription: 'Bowling',
    expectedTotalCents: 150000,
    expectedParticipants: ['Dan', 'Leo', 'Nate'],
  ),
  BillSplitGoldenCase(
    utterance: 'Hotel room 6000 split with Mark, Paul, and Gary',
    expectedDescription: 'Hotel room',
    expectedTotalCents: 600000,
    expectedParticipants: ['Mark', 'Paul', 'Gary'],
  ),
  BillSplitGoldenCase(
    utterance: 'Airbnb 8000 split with Team',
    expectedDescription: 'Airbnb',
    expectedTotalCents: 800000,
    expectedParticipants: ['Team'],
  ),
  BillSplitGoldenCase(
    utterance: 'Concert tickets 4500 split with Jessica and Ryan',
    expectedDescription: 'Concert tickets',
    expectedTotalCents: 450000,
    expectedParticipants: ['Jessica', 'Ryan'],
  ),
  BillSplitGoldenCase(
    utterance: 'Museum entry 750 split with Claire and Sam',
    expectedDescription: 'Museum entry',
    expectedTotalCents: 75000,
    expectedParticipants: ['Claire', 'Sam'],
  ),
  BillSplitGoldenCase(
    utterance: 'Train tickets 1800 split with Tom and Jerry',
    expectedDescription: 'Train tickets',
    expectedTotalCents: 180000,
    expectedParticipants: ['Tom', 'Jerry'],
  ),
  BillSplitGoldenCase(
    utterance: 'Camping supplies 2100 split with Nick and Ben',
    expectedDescription: 'Camping supplies',
    expectedTotalCents: 210000,
    expectedParticipants: ['Nick', 'Ben'],
  ),
  BillSplitGoldenCase(
    utterance: 'Road trip snacks 840 split with Steve and Tony',
    expectedDescription: 'Road trip snacks',
    expectedTotalCents: 84000,
    expectedParticipants: ['Steve', 'Tony'],
  ),

  // 41-45: "Each" / "Per head" phrasings
  BillSplitGoldenCase(
    utterance: 'Movie tickets 300 each for 3 people with Max and Sam',
    expectedDescription: 'Movie tickets',
    expectedTotalCents: 90000,
    expectedParticipants: ['Max', 'Sam'],
  ),
  BillSplitGoldenCase(
    utterance: 'Lunch buffet 400 per person split with Dave',
    expectedDescription: 'Lunch buffet',
    expectedTotalCents: 80000,
    expectedParticipants: ['Dave'],
  ),
  BillSplitGoldenCase(
    utterance: 'Festival pass 1500 each for me and Lisa',
    expectedDescription: 'Festival pass',
    expectedTotalCents: 300000,
    expectedParticipants: ['Lisa'],
  ),
  BillSplitGoldenCase(
    utterance: 'Go karting 500 each split with Kevin',
    expectedDescription: 'Go karting',
    expectedTotalCents: 100000,
    expectedParticipants: ['Kevin'],
  ),
  BillSplitGoldenCase(
    utterance: 'Escape room 600 per head with Jake and Finn',
    expectedDescription: 'Escape room',
    expectedTotalCents: 180000,
    expectedParticipants: ['Jake', 'Finn'],
  ),

  // 46-50: "Except me" / Exclusion / Recurring splits
  BillSplitGoldenCase(
    utterance: 'Groceries 1200 split with Dave and Eve except me',
    expectedDescription: 'Groceries',
    expectedTotalCents: 120000,
    expectedParticipants: ['Dave', 'Eve'],
    excludesPayer: true,
  ),
  BillSplitGoldenCase(
    utterance: 'Lunch 800 split with Dan and Carl except me',
    expectedDescription: 'Lunch',
    expectedTotalCents: 80000,
    expectedParticipants: ['Dan', 'Carl'],
    excludesPayer: true,
  ),
  BillSplitGoldenCase(
    utterance: 'Drinks 600 split with Ana and Mia except me',
    expectedDescription: 'Drinks',
    expectedTotalCents: 60000,
    expectedParticipants: ['Ana', 'Mia'],
    excludesPayer: true,
  ),
  BillSplitGoldenCase(
    utterance: 'Wifi 1200 monthly subscription split with Roommates',
    expectedDescription: 'Wifi',
    expectedTotalCents: 120000,
    expectedParticipants: ['Roommates'],
    isRecurring: true,
  ),
  BillSplitGoldenCase(
    utterance: 'Netflix 650 monthly recurring split with Bro',
    expectedDescription: 'Netflix',
    expectedTotalCents: 65000,
    expectedParticipants: ['Bro'],
    isRecurring: true,
  ),
];
