// Golden test: format signatures and direction evidence captured from the
// code BEFORE the region/institution refactor (commit c722226). All bodies are
// SYNTHETIC test messages (the ones the ingestion tests and the app self-test
// set process); none is real SMS content. Each value is
// [signature, debit, credit, notPosted].
import 'package:money_ingestion/money_ingestion.dart';
import 'package:test/test.dart';

const golden = <String, List<Object>>{
  '123456 is your OTP for txn of Rs 999.00. Do not share.': [
    '# is your otp for txn of {AMT}. do not share.', false, false, false],
  '483920 is the OTP for txn of Rs.2,499.00 at AMAZON on HDFC Bank card ending 9876. Valid 10 mins. Do not share OTP for security reasons': [
    '# is the otp for txn of {AMT} at {X} on hdfc bank card ending #. valid # mins. do not share otp for security reasons', false, false, false],
  'A transaction of Rs. 270.00 was made using your HDFC Bank Acme Plus Credit Card at me10000001 mairtel via UPI 612300004401 on 06/11/26 at 23:25. Not you?': [
    'a transaction of {AMT} {X} your hdfc bank {X} credit card at {ID} {X} via upi # on #/#/# at #:#. not you?', true, false, false],
  'A transaction of Rs. 412.75 was made using your HDFC Bank Credit Card XX7788 at cafe2041pay@hdfcbank via UPI 634567890123 on 02/12/26 at 13:05. Not you? Block your Card: SMS BLOCKPCC 7788 to 7308080808': [
    'a transaction of {AMT} {X} your hdfc bank credit card {ID} at {VPA} via upi # on #/#/# at #:#. not you? block your card: sms {X} # to #', true, false, false],
  'A transaction of Rs. 766.00 was made using your HDFC Bank Card XX1234 at blinkit.rzp@hdfcbank via UPI 612300004402 on 21/11/26 at 12:26. Not you? Block your Card: https://1.hdfc.bank.in/HDFCBK/s/smpl0003 or SMS BLOCK 9732': [
    'a transaction of {AMT} {X} your hdfc bank card {ID} at {VPA} via upi # on #/#/# at #:#. not you? block your card: {URL} or sms block #', true, false, false],
  'A transaction of Rs. 766.00 was made using your HDFC Bank Card XX9876 at blinkit.rzp@hdfcbank via UPI 612300004402 on 21/11/26 at 12:26. Not you? Block your Card: https://1.hdfc.bank.in/HDFCBK/s/smpl0004 or SMS BLOCK 9732': [
    'a transaction of {AMT} {X} your hdfc bank card {ID} at {VPA} via upi # on #/#/# at #:#. not you? block your card: {URL} or sms block #', true, false, false],
  'A transaction of Rs. 766.00 was made using your HDFC Bank Acme Plus Credit Card at blinkit.rzp@hdfcbank via UPI 612300004402 on 21/11/26 at 12:26. Not you? Block your Card: https://1.hdfc.bank.in/HDFCBK/s/smpl0003 or SMS BLOCKPCC 9732': [
    'a transaction of {AMT} {X} your hdfc bank {X} credit card at {VPA} via upi # on #/#/# at #:#. not you? block your card: {URL} or sms {X} #', true, false, false],
  'Alert: Rs 2,499.00 spent on HDFC Bank Credit Card ending 9876 at AMAZON PAY INDIA on 28-11-2026 18:22. Avl limit: Rs 1,12,000.00': [
    'alert: {AMT} spent on hdfc bank credit card ending # at {X} on #-#-# #:#. avl limit: {AMT}', true, false, false],
  'AutoPay (E-mandate) Reminder!\nYour Amazon Amt\nINR 199.00 will be deducted from HDFC Bank Credit Card xx1287\nON: 13/11/2026': [
    'autopay (e-mandate) {X}!\nyour {X}\n{AMT} will be deducted from hdfc bank credit card {ID}\non: #/#/#', true, false, true],
  'AutoPay (E-mandate) Successful!\nFor Amazon\nCurrent Txn Amt: INR199.00\nDate:13/11/2026': [
    'autopay (e-mandate) {X}!\nfor {X}\n{X} txn {X}: {AMT}\ndate:#/#/#', true, false, false],
  'E-Mandate!': [
    'e-mandate!', false, false, false],
  'E-Mandate!\nRs.2500.00 will be deducted on 04/12/26, 00:00:00\nFor Brightfund Securities Private Limited SIP mandate\nUMN 7c1e2a9b4d@okhdfcbank': [
    'e-mandate!\n{AMT} will be deducted on #/#/#, #:#:#\nfor {X} sip mandate\numn {VPA}', true, false, true],
  'E-Mandate!\nRs.6000.00 will be deducted on 01/12/26, 00:00:00\nFor Groww Invest Tech Private Limited Stocks SIP mandate\nMaintain Balance\n-HDFC Bank': [
    'e-mandate!\n{AMT} will be deducted on #/#/#, #:#:#\nfor {X} sip mandate\n{X} balance\n-hdfc bank', true, false, true],
  'E-Mandate!\nRs.6000.00 will be deducted on 01/12/26, 00:00:00\nFor X mandate': [
    'e-mandate!\n{AMT} will be deducted on #/#/#, #:#:#\nfor {X} mandate', true, false, true],
  'E-Mandate! Rs.5000.00 will be deducted on 07/03/26 For Acme Invest SIP': [
    'e-mandate! {AMT} will be deducted on #/#/# for {X} sip', true, false, true],
  'INR 5.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26': [
    '{AMT} deposited in hdfc bank a/c {ID} on #-{X}-#', false, true, false],
  'Payment of Rs.18,450.00 received towards your HDFC Bank Credit Card XX9876 on 25-11-26. Thank you.': [
    'payment of {AMT} received towards your hdfc bank credit card {ID} on #-#-#. thank you.', false, true, false],
  'Received Rs.140.00\nFrom HDFC Bank A/C *7709\nTo REKHA MANOHAR\nOn 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'received {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', false, true, false],
  'Received Rs.500.00 in your A/c XX5678 from person1@okaxis on 30-11-26. UPI Ref 633398765432. Avl Bal Rs.12,340.55 -HDFC Bank': [
    'received {AMT} in your a/c {ID} from {VPA} on #-#-#. upi ref #. avl bal {AMT} -hdfc bank', false, true, false],
  'Rs 10.00 debited from A/c XX1234 on 01-12-26': [
    '{AMT} debited from a/c {ID} on #-#-#', true, false, false],
  'Rs 10.00 debited from a/c 1234 on 01-12-26': [
    '{AMT} debited from a/c # on #-#-#', true, false, false],
  'Rs 10.505 debited from a/c 1234': [
    '{AMT} debited from a/c #', true, false, false],
  'Rs 100 debited and refund credited for order 42': [
    '{AMT} debited and refund credited for {X} #', true, true, false],
  'Rs 199.00 used on HDFC Bank ACME Card at AMAZON INDIA CYBS SI on 13/11/26 22:27.Not You?': [
    '{AMT} {X} on hdfc bank {X} card at {X} on #/#/# #:#.not you?', true, false, false],
  'Rs 42 spent on card 4321 at CAFE': [
    '{AMT} spent on card # at {X}', true, false, false],
  'Rs 500.00 debited from A/c XX1234. Avl Bal Rs 12,000.00': [
    '{AMT} debited from a/c {ID}. avl bal {AMT}', true, false, false],
  'Rs 99.00 debited from A/c XX5678 on 02-12-26': [
    '{AMT} debited from a/c {ID} on #-#-#', true, false, false],
  'Rs 999.00 txn OTP is 123456. Do not share.': [
    '{AMT} txn otp is #. do not share.', false, false, false],
  'Rs. 1,23,456.50 credited to a/c XX9876 on 01-12-26 by NEFT': [
    '{AMT} credited to a/c {ID} on #-#-# by neft', false, true, false],
  'Rs.1,299.50 debited from your HDFC Bank Credit Card XX9876 to swiggy@icici on 02-12-26. UPI Ref 698765432109. Not you? Call 18002586161': [
    '{AMT} debited from your hdfc bank credit card {ID} to {VPA} on #-#-#. upi ref #. not you? call #', true, false, false],
  'Rs.199.00 refunded to your HDFC Bank Card 4321 by SWIGGY on 29-11-26. Ref 701234567890': [
    '{AMT} refunded to your hdfc bank card # by {X} on #-#-#. ref #', false, true, false],
  'Rs.2000.00 withdrawn from A/c XX5678 at ATM HDFC0001234 KORAMANGALA on 27-11-26. Avl Bal Rs.10,340.55': [
    '{AMT} withdrawn from a/c {ID} at atm {ID} {X} on #-#-#. avl bal {AMT}', true, false, false],
  'Rs.299.00 will be deducted from HDFC Bank A/c 4455 for Streamly Media': [
    '{AMT} will be deducted from hdfc bank a/c # for {X}', true, false, true],
  'Rs.450.00 debited from your HDFC Bank Credit Card XX1234 to zomato.payu@hdfcbank on 01-12-26. UPI Ref 612345678901. Not you? Call 18002586161': [
    '{AMT} debited from your hdfc bank credit card {ID} to {VPA} on #-#-#. upi ref #. not you? call #', true, false, false],
  'Rs.5000.00 is due on 07/03/26 for Acme Invest SIP. Please keep funds ready.': [
    '{AMT} is due on #/#/# for {X} sip. {X}.', false, false, false],
  'Sent Rs.0.44\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\nRef 612300004405\nNot You?': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto hdfc bank {X} credit\non #/#/#\nref #\nnot you?', true, false, false],
  'Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo GROWW INVEST TECH PRIVATE LIMITED-JOHN\nOn 30/11/26': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#', true, false, false],
  'Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo REKHA\nOn 30/11/26': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#', true, false, false],
  'Sent Rs.10.00\nFrom HDFC Bank A/C *7709\nTo X': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}', true, false, false],
  'Sent Rs.120.00 From HDFC Bank A/C *5678 To RAPIDO On 01/12/26 Ref 634512345678 Not You? Call 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT} from hdfc bank a/c *# to {X} on #/#/# ref # not you? call #/sms block upi to #', true, false, false],
  'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo MR. RAHUL K\nOn 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', true, false, false],
  'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo REKHA MANOHAR\nOn 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', true, false, false],
  'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo SWIGGY\nOn 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', true, false, false],
  'Sent Rs.140.00\nFrom HDFC Bank A/C *7709\nTo Zomato Ltd\nOn 30/11/26\nRef 612345678901\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', true, false, false],
  'Sent Rs.20.00\nFrom HDFC Bank A/C *7709\nTo ZOMATO\nOn 29/11/26': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#', true, false, false],
  'Sent Rs.250.00 From Bank A/C *1234 To zomato@hdfcbank On 01/12/26 Ref 612345678901': [
    'sent {AMT} from bank a/c *# to {VPA} on #/#/# ref #', true, false, false],
  'Sent Rs.299.00 from HDFC Bank A/c 4455 To Streamly Media. Next payment due on 02/01/27': [
    'sent {AMT} from hdfc bank a/c # to {X} payment due on #/#/#', true, false, false],
  'Sent Rs.99.50\nFrom HDFC Bank A/C *7709\nTo Zomato Ltd\nOn 30/11/26\nRef 698765432109\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto {X}\non #/#/#\nref #\nnot you?\ncall #/sms block upi to #', true, false, false],
  'Spent Rs.1,020.40 On HDFC Bank Card 4321 At UBER INDIA SYSTEMS On 2026-12-02:09:01:02. Not You? Call 18002586161': [
    'spent {AMT} on hdfc bank card # at {X} on #-#-#:#:#:#. not you? call #', true, false, false],
  'Spent Rs.1,020.40 On HDFC Bank Card 5678 At UBER INDIA SYSTEMS On 2026-12-02:09:01:02. Not You? Call 18002586161': [
    'spent {AMT} on hdfc bank card # at {X} on #-#-#:#:#:#. not you? call #', true, false, false],
  'Spent Rs.119 From HDFC Bank Card x1469 At SPOTIFY SI': [
    'spent {AMT} from hdfc bank card {ID} at {X}', true, false, false],
  'Spent Rs.2194.39 From HDFC Bank Card x1469 At OPENAI *CHATGPT SUBSCR On 2026-12-01:16:26:21 Bal Rs.111521.60 Not You?': [
    'spent {AMT} from hdfc bank card {ID} at {X} *{X} on #-#-#:#:#:# bal {AMT} not you?', true, false, false],
  'Spent Rs.250 On HDFC Bank Card 5678 At ZOMATO LIMITED On 2026-12-01:14:49:45. Not You? Call 18002586161': [
    'spent {AMT} on hdfc bank card # at {X} on #-#-#:#:#:#. not you? call #', true, false, false],
  'UPI Mandate:\nSent Rs.130.00\nfrom HDFC Bank A/c 7709\nTo Google Play\n29/11/26\nRef 612300004403\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808': [
    'upi mandate:\nsent {AMT}\nfrom hdfc bank a/c #\nto {X}\n#/#/#\nref #\nnot you? call #/sms block upi to #', true, false, false],
  'UPI Mandate:\nSent Rs.299.00\nfrom HDFC Bank A/c 4455\nTo Streamly Media\n02/12/26\nRef 523498761234\nNot You? Call 18002586161': [
    'upi mandate:\nsent {AMT}\nfrom hdfc bank a/c #\nto {X}\n#/#/#\nref #\nnot you? call #', true, false, false],
  'UPI Mandate:\nSent Rs.299.00\nfrom HDFC Bank A/c 4455\nTo Streamly Media\n02/12/26\nRef 523498761234\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808': [
    'upi mandate:\nsent {AMT}\nfrom hdfc bank a/c #\nto {X}\n#/#/#\nref #\nnot you? call #/sms block upi to #', true, false, false],
  'UPI Mandate:\nSent Rs.499.00\nfrom HDFC Bank A/c 7709\nTo NETFLIX COM\n29/11/26\nRef 612300004403\nNot You? Call 18002586161/SMS BLOCK UPI to 7308080808': [
    'upi mandate:\nsent {AMT}\nfrom hdfc bank a/c #\nto {X}\n#/#/#\nref #\nnot you? call #/sms block upi to #', true, false, false],
  'UPI Mandate:\nSent Rs.6000.00\nfrom HDFC Bank A/c 7709\nTo ICCL GROWW AUTOPAY\n03/11/26': [
    'upi mandate:\nsent {AMT}\nfrom hdfc bank a/c #\nto {X} autopay\n#/#/#', true, false, false],
  'UPI Mandate: Sent Rs.199.00 from HDFC Bank A/c 1111 To Acme Music 05/03/26 Ref 498765432109': [
    'upi mandate: sent {AMT} from hdfc bank a/c # to {X} #/#/# ref #', true, false, false],
  'Update! INR 18,250.00 deposited in HDFC Bank A/c XX4455 on 02-DEC-26 for NEFT Cr-WXYZ0009876-NORTHWIND SYSTEMS LIMITED-RAO-WXYZN98765432101 Avl bal INR 52,000.00': [
    'update! {AMT} deposited in hdfc bank a/c {ID} on #-{X}-# for neft cr-{ID}-{X}-{ID} avl bal {AMT}', false, true, false],
  'Update! INR 5,000.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26 for NEFT Cr-HSBC0000123-ABC PQR-HSBCN33412345678 Avl bal INR 9,000.00': [
    'update! {AMT} deposited in hdfc bank a/c {ID} on #-{X}-# for neft cr-{ID}-{X}-{ID} avl bal {AMT}', false, true, false],
  'Update! INR 5,000.00 deposited in HDFC Bank A/c XX7709 on 30-NOV-26 for NEFT Cr-HSBC0000123-ABC XYZ-HSBCN33499999999 Avl bal INR 9,000.00': [
    'update! {AMT} deposited in hdfc bank a/c {ID} on #-{X}-# for neft cr-{ID}-{X}-{ID} avl bal {AMT}', false, true, false],
  'Update! INR 85,000.00 deposited in HDFC Bank A/c XX5678 on 01-DEC-26 for NEFT Cr-ACME TECHNOLOGIES PVT LTD. Avl bal INR 97,340.55': [
    'update! {AMT} deposited in hdfc bank a/c {ID} on #-{X}-# for neft cr-{X}. avl bal {AMT}', false, true, false],
  'Welcome Bonus\nGet 10% cashback up to Rs.50 on your first load of min Rs.100 on HDFC Bank Digital Rupee app. Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0001 T&C': [
    '{X}\n{X} #% {X} to {AMT} on your {X} of min {AMT} on hdfc bank {X}: {URL} {X}', false, false, false],
  'Welcome Bonus\nGet 10% cashback up to Rs.50 on your first load of min Rs.100 on HDFC Bank Digital Rupee app. Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0002 T&C': [
    '{X}\n{X} #% {X} to {AMT} on your {X} of min {AMT} on hdfc bank {X}: {URL} {X}', false, false, false],
  'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX mandate. To cancel visit hdfcbank.com': [
    'your hdfc bank card # will be debited {AMT} on #-#-# towards {X} mandate. to {X} visit hdfcbank.{X}', true, false, true],
  'Your HDFC Bank Card 9876 will be debited Rs.649.00 on 05-12-26 towards NETFLIX.': [
    'your hdfc bank card # will be debited {AMT} on #-#-# towards {X}.', true, false, true],
  'Your UPI txn of Rs.300.00 to swiggy@icici from A/c XX5678 failed on 01-12-26.': [
    'your upi txn of {AMT} to {VPA} from a/c {ID} failed on #-#-#.', false, false, true],
  'Your UPI txn of Rs.300.00 to swiggy@icici from A/c XX5678 failed on 01-12-26. Amount if debited will be reversed. Ref 612398765411': [
    'your upi txn of {AMT} to {VPA} from a/c {ID} failed on #-#-#. amount if debited will be reversed. ref #', true, false, true],
  'Your parcel is out for delivery': [
    'your {X} is {X} for {X}', false, false, false],
  'Your statement is ready. Login to NetBanking.': [
    'your statement is {X} to netbanking.', false, false, false],
  'e-mandate registered': [
    'e-mandate {X}', false, false, true],
  'Welcome Bonus\nGet 10% cashback on HDFC Bank Digital Rupee app. Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0001 T&C': [
    '{X}\n{X} #% {X} on hdfc bank {X}: {URL} {X}', false, false, false],
  'Welcome Bonus\nGet 10% cashback on HDFC Bank Digital Rupee app. Load: https://1.hdfc.bank.in/HDFCBK/s/smpl0002 T&C': [
    '{X}\n{X} #% {X} on hdfc bank {X}: {URL} {X}', false, false, false],
  'Sent Rs.1.20\nFrom HDFC Bank A/C *7709\nTo HDFC BANK DIGITAL CREDIT \nOn 30/11/26\nRef 612300004405\nNot You?': [
    'sent {AMT}\nfrom hdfc bank a/c *#\nto hdfc bank {X} credit\non #/#/#\nref #\nnot you?', true, false, false],
};

void main() {
  test('signatures and direction evidence are unchanged', () {
    for (final e in golden.entries) {
      final v = e.value;
      expect(templateSignature(e.key), v[0], reason: e.key);
      expect(debitEvidence.hasMatch(e.key), v[1], reason: 'debit: ${e.key}');
      expect(creditEvidence.hasMatch(e.key), v[2], reason: 'credit: ${e.key}');
      expect(notPostedEvidence.hasMatch(e.key), v[3], reason: 'notPosted: ${e.key}');
    }
  });

  test('vocabulary membership is unchanged', () {
    expect(
      ['hdfc', 'hdfcbank', 'paytm', 'amazon', 'icici'].map(isVocabWord).toList(),
      [true, true, false, false, false],
    );
  });
}
