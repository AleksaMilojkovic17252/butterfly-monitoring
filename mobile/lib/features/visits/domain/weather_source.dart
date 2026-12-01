// Where one set (start or end) of a visit's weather came from (T085), as the
// server stores it in `weather_source_start` and `weather_source_end`. Null,
// like the server's `manual`, means the observer typed it.

/// Filled in by Auto-fill weather and not changed since.
const weatherSourceAutofill = 'edr_autofill';

/// Filled in by Auto-fill weather, then changed by hand.
const weatherSourceAutofillEdited = 'edr_autofill_edited';

/// Whether a set with this [source] was auto-filled, so it may hold simulated
/// values, edited since or not.
bool isAutofilled(String? source) =>
    source == weatherSourceAutofill || source == weatherSourceAutofillEdited;

/// [source] after the observer changed a weather value by hand: an auto-filled
/// set becomes an edited one, anything else stays.
String? weatherSourceAfterEdit(String? source) =>
    source == weatherSourceAutofill ? weatherSourceAutofillEdited : source;
