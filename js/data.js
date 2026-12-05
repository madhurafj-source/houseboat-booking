// Words and facts shown on the guest website. Edit the text here; no coding needed.
window.SITE = {
  contact: {
    phone: "+91 98950 10000",
    phoneLink: "919895010000",
    other: ["+91 83479 12345", "+91 97468 81234", "+91 80751 20069"],
    email: "info@mytripboathouse.com",
    address: "Chungam Kannitta Road, Pallathuruthy, Alappuzha, Kerala 688011",
    hours: "6 AM to 10 PM, every day",
  },
  // Set a number such as "4.8" to show a Google rating in the footer. Leave empty to hide it.
  googleRating: "",
  times: {
    full: "Check-in 11 AM, check-out 9 AM next day",
    day: "Check-in 11 AM, back by 6 PM",
  },
};

window.STATES = ['Andhra Pradesh','Arunachal Pradesh','Assam','Bihar','Chhattisgarh','Goa','Gujarat','Haryana','Himachal Pradesh','Jharkhand','Karnataka','Kerala','Madhya Pradesh','Maharashtra','Manipur','Meghalaya','Mizoram','Nagaland','Odisha','Punjab','Rajasthan','Sikkim','Tamil Nadu','Telangana','Tripura','Uttar Pradesh','Uttarakhand','West Bengal'];
window.UTS = ['Andaman and Nicobar Islands','Chandigarh','Dadra and Nagar Haveli and Daman and Diu','Delhi','Jammu and Kashmir','Ladakh','Lakshadweep','Puducherry'];

// What guests can do. "book" ones go to the boat list; the others become an enquiry.
window.EXPERIENCES = [
  { id: "overnight", title: "Overnight houseboat", book: "full", scope: "boat",
    line: "Board at 11 AM, sleep on the water, get off at 9 AM the next day.",
    body: "Book the whole boat for your group. Lunch, evening tea, dinner and breakfast are cooked on board. Choose veg or non-veg, and add a birthday or honeymoon decoration if you like." },
  { id: "shared", title: "One room on a shared houseboat", book: "full", scope: "room",
    line: "Travelling as a couple or a small family? Book a single room.",
    body: "Pick one room on a boat with several rooms. The rest of the boat stays free for other guests, so the price is lower than hiring the whole boat." },
  { id: "day", title: "Day cruise", book: "day", scope: "boat",
    line: "11 AM to 6 PM on the backwaters, lunch on board.",
    body: "A full day on the water without the night. Book the whole boat or a single room." },
  { id: "shikara", title: "Shikara ride", enquiry: "shikara",
    line: "A narrow wooden boat through the small canals, one to four hours.",
    body: "Shikaras reach the quiet canals and villages that large houseboats cannot enter. Tell us your date and group size and we will send you the options." },
  { id: "speedboat", title: "Speed boat", enquiry: "speedboat",
    line: "A quick, fast trip on the open lake for small groups.",
    body: "Good for a short outing when you do not have time for a cruise. Send us a few details and we will confirm the timing and price." },
];

window.ROUTES = ["Alappuzha round cruise", "Punnamada Lake tour", "Pathiramanal Island cruise", "Kainakary village cruise", "Champakulam backwater route"];

window.PACKAGES = [
  { id: "munnar", name: "Munnar", days: "2 to 4 days", line: "Tea gardens, cool hills and misty viewpoints." },
  { id: "thekkady", name: "Thekkady", days: "2 to 3 days", line: "Periyar forest, spice farms and a boat ride on the lake." },
  { id: "fort-kochi", name: "Fort Kochi", days: "1 to 2 days", line: "Old harbour streets, Chinese fishing nets and cafes." },
  { id: "varkala", name: "Varkala", days: "2 to 3 days", line: "Cliff-top beach with the sea below." },
  { id: "kovalam", name: "Kovalam", days: "2 to 3 days", line: "Crescent beaches and a lighthouse near Thiruvananthapuram." },
  { id: "wayanad", name: "Wayanad", days: "3 to 4 days", line: "Forest, waterfalls and hill roads." },
  { id: "athirappilly", name: "Athirappilly", days: "1 to 2 days", line: "Kerala's largest waterfall, inside green forest." },
  { id: "vagamon", name: "Vagamon", days: "2 days", line: "Rolling meadows and pine forests." },
  { id: "honeymoon", name: "Honeymoon in Kerala", days: "4 to 6 days", line: "Hills, a houseboat night and a beach, planned for two." },
  { id: "family", name: "Family holiday", days: "4 to 6 days", line: "An easy mix of backwaters, hills and wildlife for all ages." },
];

window.FAQ = [
  { g: "Booking", q: "How do I book a houseboat?", a: "Open Boats, choose a boat, pick your date, and enter your details. You pay online with UPI, card or net banking, and your booking reference appears on the screen." },
  { g: "Booking", q: "Can I book just one room?", a: "Yes. On boats with more than one room you can book a single room or the whole boat. If any room is booked on a date, the whole boat is no longer available for hire that day." },
  { g: "Booking", q: "What is the difference between overnight and a day cruise?", a: "An overnight stay starts at 11 AM and ends at 9 AM the next day. A day cruise runs from 11 AM to 6 PM. You can book either as a whole boat or as a single room." },
  { g: "Payment", q: "Do I have to pay the full amount?", a: "No. You can pay an advance now and the rest when you board, or pay everything online. The advance percentage is shown before you pay." },
  { g: "Payment", q: "How long is my boat held while I pay?", a: "For about half an hour after you press Pay. If the payment does not go through, the boat is released and you can try again." },
  { g: "On board", q: "Is food included?", a: "Yes. Meals are included in the price. Choose veg or non-veg when you book." },
  { g: "On board", q: "Is air conditioning available?", a: "Only some boats have AC. On those boats you can choose AC or non-AC, and the price shows for each." },
  { g: "On board", q: "Can you arrange a birthday or honeymoon decoration?", a: "Yes. Choose it when you book, and add any details in the notes box." },
  { g: "Timing", q: "What time do I board and leave?", a: "Overnight stays board at 11 AM and leave at 9 AM the next day. Day cruises board at 11 AM and return by 6 PM. We message you the boarding point after you book." },
  { g: "Changes", q: "What if I need to cancel or change the date?", a: "Our cancellation and date change rules are on the Cancellation page. For a date change, call us as early as you can." },
];

window.POSTS = [
  { id: "best-time", title: "The best time to book a houseboat in Alappuzha", date: "2026-11-20", read: "3 min",
    intro: "October to March is the most comfortable season. June to September is quieter and cheaper.",
    body: [
      "October to March has clear skies and cooler evenings, which makes it the most popular time for a houseboat stay. It is also when boats fill up first, especially around Christmas and New Year, so book early for those dates.",
      "From June to September the monsoon turns the backwaters bright green. Rain can be heavy and the sky is often grey, but the rates are at their lowest and the water is calm and quiet. If you do not mind some rain, this is good value.",
      "April and May are warm. An AC boat makes the night comfortable, and the early morning on the water is still lovely. Choose a day cruise only if you prefer to avoid the hottest hours in the evening.",
      "Weekends and festival dates cost more than weekdays. If your dates are flexible, check a weekday on the boat's calendar. The price for each day is shown there."
    ] },
  { id: "pack", title: "What to pack for a night on a houseboat", date: "2026-11-12", read: "2 min",
    intro: "Light clothes, a few small things for the water, and a power bank.",
    body: [
      "Wear light cotton clothes, and bring one warmer layer for the early morning. Soft shoes or sandals are enough because you spend most of the time on board.",
      "Bring sunscreen, a hat, and insect repellent for the evening. A small torch and a power bank help because charging points on a boat are limited.",
      "Carry a photo ID for each guest and keep your booking reference handy. Your phone is the best camera for the sunrise, so keep it charged.",
      "If anyone in your group has a food preference or allergy, add it in the notes box when you book so the cook knows in advance."
    ] },
  { id: "day-or-night", title: "Day cruise or overnight stay: which one is for you?", date: "2026-10-28", read: "3 min",
    intro: "A day cruise shows you the backwaters. A night on board lets you live on them.",
    body: [
      "A day cruise runs from 11 AM to 6 PM. You get a long, relaxed time on the water with lunch, and you are back on land for the evening. It suits short trips, older family members, and anyone not sure about sleeping on a boat.",
      "An overnight stay runs from 11 AM to 9 AM the next day. You see the sunset on the water, have dinner on deck, sleep on board, and wake to a quiet morning. Most guests find this the experience they came for.",
      "Either one can be booked as a whole boat or as a single room. A single room is the best value for a couple. The whole boat is better for a group that wants privacy."
    ] },
];

// Policies. Please read these once and change anything that is not right for your business.
window.POLICY = {
  cancellation: {
    title: "Cancellation and refunds",
    review: true,
    sections: [
      { h: "If you cancel", items: [
        "More than 30 days before check-in: 10% of the booking is kept.",
        "15 to 30 days before check-in: 25% is kept.",
        "7 to 14 days before check-in: 50% is kept.",
        "Less than 7 days before check-in: no refund.",
        "Peak dates, 15 December to 10 January: bookings cannot be refunded.",
      ] },
      { h: "Refunds", items: ["Refunds are returned to the original payment method within 7 to 10 working days."] },
      { h: "Changing your date", items: ["You can change your date free of charge up to 7 days before check-in, if the boat is free on the new date."] },
      { h: "Bad weather", items: ["If sailing is stopped for safety reasons, we move your trip to another date or refund it in full."] },
    ] },
  terms: {
    title: "Terms and conditions",
    review: true,
    sections: [
      { h: "Your booking", items: [
        "A booking is confirmed when the payment is received. Until then the boat is held for a short time only.",
        "Each booking is for one night or one day cruise on the date you choose. Prices depend on the check-in date.",
        "Check-in is at 11 AM. Overnight stays end at 9 AM the next day. Day cruises end at 6 PM.",
      ] },
      { h: "On board", items: [
        "Meals are included. Please tell us about any food allergy when you book.",
        "Guests must follow the crew's safety instructions and wear life jackets when asked.",
        "Please look after the boat. Damage caused by a guest may be charged.",
        "Illegal activity and unsafe behaviour on board are not allowed.",
      ] },
      { h: "Changes by us", items: ["We may change or cancel a trip because of weather, safety or a boat fault. If we do, we offer another date or a full refund."] },
    ] },
  privacy: {
    title: "Privacy policy",
    review: true,
    sections: [
      { h: "What we collect", items: ["Your name, phone number, email, state, and the details you give for your booking, such as food choice and notes."] },
      { h: "Why", items: ["To confirm and run your booking, to contact you about your trip, and to keep a record of payments."] },
      { h: "Payments", items: ["Payments are handled by Razorpay. We never see or store your card, UPI or bank details."] },
      { h: "Sharing", items: ["We do not sell your details. We share them only with the people who need them to run your trip, and when the law requires it."] },
      { h: "Your choices", items: ["To see, correct or delete your details, call us or write to " + "info@mytripboathouse.com" + "."] },
    ] },
  shuttle: {
    title: "Airport and railway pick-up",
    review: false,
    sections: [
      { h: "Getting to the boat", items: [
        "We can arrange a car from Alappuzha railway station, Kochi airport or other places in Kerala.",
        "Tell us your arrival time and place when you book, or call us, and we will quote a price.",
      ] },
    ] },
};
