import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:the_app/core/clock.dart';
import 'package:the_app/core/format.dart';
import 'package:the_app/core/id.dart';
import 'package:the_app/core/theme.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/pages/hub/heart.dart';
import 'package:the_app/pages/hub/heart_visuals.dart';
import 'package:the_app/providers/heart_provider.dart';
import 'package:the_app/widgets/confirm_dialog.dart';
import 'package:the_app/widgets/danger_button.dart';
import 'package:the_app/widgets/date_pick.dart';
import 'package:the_app/widgets/discard_scope.dart';
import 'package:the_app/widgets/low_handles.dart';
import 'package:the_app/widgets/pull_down_list.dart';

/// One of the three numbers: its field, and what it accepts.
class _Number {
  final int min;
  final int max;
  final TextEditingController text;
  final focus = FocusNode();

  /// The text before the last change (to tell typing from deleting).
  String _before;

  /// The field before it, which a backspace in this one, empty, goes to.
  final _Number? previous;

  _Number(int? value, {required this.min, required this.max, this.previous})
      : text = TextEditingController(text: value?.toString() ?? ''),
        _before = value?.toString() ?? '' {
    if (previous != null) focus.addListener(_mark);
  }

  /// Nothing seen, before the digits while it's typed in: a phone's
  /// keyboard says nothing of a backspace in an empty field, but does of
  /// one that takes this away.
  static const mark = '\u200B';

  void _mark() {
    if (focus.hasFocus == text.text.startsWith(mark)) return;
    final shift = focus.hasFocus ? 1 : -1;
    final at = text.selection;
    final all = focus.hasFocus ? '$mark$digits' : digits;
    int moved(int offset) => (offset + shift).clamp(0, all.length);
    text.value = TextEditingValue(
      text: all,
      selection: at.isValid
          ? TextSelection(
              baseOffset: moved(at.baseOffset),
              extentOffset: moved(at.extentOffset),
            )
          : TextSelection.collapsed(offset: all.length),
    );
  }

  /// To be typed in, from its end.
  void enter() {
    text.selection = TextSelection.collapsed(offset: text.text.length);
    focus.requestFocus();
  }

  /// What's typed, without the [mark].
  String get digits => text.text.replaceAll(mark, '');

  bool get isEmpty => digits.isEmpty;
  int? get value => int.tryParse(digits);

  /// Within what's accepted.
  bool get isFine => switch (value) {
        final v? => v >= min && v <= max,
        null => false,
      };

  /// No further digit could fit (three, or more would be over the most).
  bool get isFull => digits.length >= 3 || (value != null && value! * 10 > max);

  /// Whether the change just made typed its last digit.
  bool filledUp() {
    final grew = digits.length > _before.length;
    _before = digits;
    return grew && isFull;
  }

  /// Said under it, once it's typed (full, or left).
  String? get error =>
      isEmpty || isFine || (focus.hasFocus && !isFull) ? null : '$min to $max';

  void dispose() {
    text.dispose();
    focus.dispose();
  }
}

/// Three digits at most, after the [_Number.mark] if [marked]. Only a
/// backspace on the mark alone leaves nothing at all.
class _Digits extends TextInputFormatter {
  final bool marked;

  const _Digits({required this.marked});

  static final _other = RegExp('[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    if (oldValue.text == _Number.mark && newValue.text.isEmpty) return newValue;
    final digits = newValue.text.replaceAll(_other, '');
    if (digits.length > 3 && oldValue.text.replaceAll(_other, '').length == 3) {
      return oldValue;
    }
    final kept = digits.length > 3 ? digits.substring(0, 3) : digits;
    final end = newValue.selection.extentOffset.clamp(0, newValue.text.length);
    final before =
        newValue.text.substring(0, end).replaceAll(_other, '').length;
    final mark = marked ? _Number.mark : '';
    return TextEditingValue(
      text: '$mark$kept',
      selection: TextSelection.collapsed(
          offset: mark.length + before.clamp(0, kept.length)),
    );
  }
}

/// A measurement (`docs/HEART_SPEC.md`): blood pressure, pulse or both,
/// palpitations, a note, and when (now, unless changed; *Round* takes it
/// to the nearest half hour). Saved as it's changed, once it has a blood
/// pressure or a pulse; a number not finished leaves what was saved, and
/// back says so. Delete at the end, asked first, with Undo.
class HeartReadingPage extends ConsumerStatefulWidget {
  /// The measurement to open, or null for a new one.
  final String? readingId;

  const HeartReadingPage({super.key, this.readingId});

  @override
  ConsumerState<HeartReadingPage> createState() => _HeartReadingPageState();
}

class _HeartReadingPageState extends ConsumerState<HeartReadingPage> {
  /// As it was when the page opened (null: a new one), for Discard.
  late final HeartReading? _original;
  late final String _id;
  late final _Number _upper;
  late final _Number _lower;
  late final _Number _pulse;
  late final TextEditingController _note;
  late bool _palpitations;

  /// When, as set; [_rounded]: kept to the nearest half hour of it.
  late DateTime _exact;
  bool _rounded = false;

  DateTime get _at => _rounded ? HeartReading.roundToHalfHour(_exact) : _exact;

  HeartNotifier get _notifier => ref.read(heartProvider.notifier);
  DateTime get _now => ref.read(clockProvider)();

  @override
  void initState() {
    super.initState();
    final r = ref.read(heartProvider).byId(widget.readingId ?? '');
    _original = r;
    _id = r?.id ?? generateId();
    _upper = _Number(r?.upper,
        min: HeartReading.upperMin, max: HeartReading.upperMax);
    _lower = _Number(r?.lower,
        min: HeartReading.lowerMin,
        max: HeartReading.lowerMax,
        previous: _upper);
    _pulse = _Number(r?.pulse,
        min: HeartReading.pulseMin,
        max: HeartReading.pulseMax,
        previous: _lower);
    _note = TextEditingController(text: r?.note ?? '');
    _palpitations = r?.palpitations ?? false;
    final now = _now;
    _exact =
        r?.at ?? DateTime(now.year, now.month, now.day, now.hour, now.minute);
    for (final n in [_upper, _lower, _pulse]) {
      n.focus.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _upper.dispose();
    _lower.dispose();
    _pulse.dispose();
    _note.dispose();
    super.dispose();
  }

  /// The blood pressure's two numbers both in, and the right way round.
  bool get _pressureFine =>
      _upper.isFine && _lower.isFine && _lower.value! < _upper.value!;

  bool get _pressureEmpty => _upper.isEmpty && _lower.isEmpty;

  /// The lower number not under the upper, both fine by themselves.
  bool get _swapped => _upper.isFine && _lower.isFine && !_pressureFine;

  /// One blood pressure number without the other, both fields left.
  String? _missing(_Number of) => of.isEmpty &&
          !_pressureEmpty &&
          !_upper.focus.hasFocus &&
          !_lower.focus.hasFocus
      ? 'Missing'
      : null;

  /// Keeps the measurement as it is now. A part not finished keeps what
  /// was saved of it; a new one with nothing to keep is dropped.
  void _change() {
    setState(() {});
    final saved = ref.read(heartProvider).byId(_id);
    var upper = _pressureFine ? _upper.value : null;
    var lower = _pressureFine ? _lower.value : null;
    var pulse = _pulse.isFine ? _pulse.value : null;
    if (!_pressureFine && !_pressureEmpty) {
      upper = saved?.upper;
      lower = saved?.lower;
    }
    if (!_pulse.isFine && !_pulse.isEmpty) pulse = saved?.pulse;
    if (upper == null && pulse == null) {
      if (_original == null) {
        if (saved != null) _notifier.delete(_id);
        return;
      }
      // One from before is never emptied: its numbers stay.
      upper = saved?.upper;
      lower = saved?.lower;
      pulse = saved?.pulse;
      if (upper == null && pulse == null) return; // deleted elsewhere
    }
    _notifier.save(HeartReading(
      id: _id,
      at: _at,
      upper: upper,
      lower: lower,
      pulse: pulse,
      palpitations: _palpitations,
      note: _note.text,
    ));
  }

  /// A number typed: kept, and on to [next] (still empty) once it's full.
  /// A backspace with nothing left to delete: to the one before, its
  /// digits as they are.
  void _typed(_Number number, [_Number? next]) {
    if (number.previous case final previous? when number.text.text.isEmpty) {
      previous.enter();
      return;
    }
    final full = number.filledUp();
    _change();
    if (full && number.isFine && next != null && next.isEmpty) {
      next.focus.requestFocus();
    }
  }

  /// What isn't finished, or null.
  String? get _unfinished {
    if (_pressureEmpty && _pulse.isEmpty) {
      return _original != null || _palpitations || _note.text.trim().isNotEmpty
          ? 'It needs a blood pressure or a pulse.'
          : null;
    }
    if (!_pressureEmpty && !_pressureFine) {
      if (_upper.isEmpty) return 'The upper number is missing.';
      if (_lower.isEmpty) return 'The lower number is missing.';
      return _swapped
          ? 'The lower number must be under the upper one.'
          : 'The blood pressure isn\'t right.';
    }
    return _pulse.isEmpty || _pulse.isFine ? null : 'The pulse isn\'t right.';
  }

  bool _asking = false;

  /// Back with something not finished: said, rather than lost silently.
  bool _handleBack() {
    final unfinished = _unfinished;
    if (unfinished == null) return false;
    if (!_asking) _askToLeave(unfinished);
    return true;
  }

  Future<void> _askToLeave(String unfinished) async {
    _asking = true;
    final saved = ref.read(heartProvider).byId(_id);
    final kept = [
      if (saved?.hasPressure ?? false) '${saved!.upper}/${saved.lower}',
      if (saved?.pulse != null) '${saved!.pulse} bpm',
    ].join(' and ');
    final leave = await showConfirmDialog(
      context,
      title: 'Leave it unfinished?',
      message:
          '$unfinished ${saved == null ? 'Nothing will be saved.' : 'It will be saved with $kept.'}',
      confirmLabel: 'Leave',
      cancelLabel: 'Keep editing',
    );
    _asking = false;
    if (leave && mounted) Navigator.of(context).pop();
  }

  /// [at], or now if that hasn't come yet (said).
  void _setTime(DateTime at) {
    final now = _now;
    if (at.isAfter(now)) {
      at = DateTime(now.year, now.month, now.day, now.hour, now.minute);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('That time hasn\'t come yet: set to now'),
        ));
    }
    _exact = at;
    _change();
  }

  Future<void> _pickDay() async {
    // A field typed in lets go first, or the keyboard comes back once the
    // picker closes.
    FocusManager.instance.primaryFocus?.unfocus();
    final today = dayOf(_now);
    final day = await pickDate(
      context,
      today: today,
      value: _exact,
      first: DateTime(today.year - 20),
      last: today,
    );
    if (day == null || !mounted) return;
    _setTime(
        DateTime(day.year, day.month, day.day, _exact.hour, _exact.minute));
  }

  Future<void> _pickTime() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_at),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null || !mounted) return;
    // A time picked is that time, on the day shown.
    final day = _at;
    _rounded = false;
    _setTime(DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  /// Asked first, then gone, with Undo.
  Future<void> _delete(HeartReading reading) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this measurement?',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final notifier = _notifier..delete(reading.id);
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('Measurement deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => notifier.save(reading),
        ),
      ));
  }

  Widget _field(
    _Number number, {
    required String key,
    required String label,
    String? error,
    _Number? next,
    bool autofocus = false,
  }) =>
      Expanded(
        child: TextField(
          key: Key(key),
          selectionControls: lowHandles,
          controller: number.text,
          focusNode: number.focus,
          autofocus: autofocus,
          keyboardType: TextInputType.number,
          textInputAction:
              next == null ? TextInputAction.done : TextInputAction.next,
          inputFormatters: [
            _Digits(marked: number.previous != null),
          ],
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: label,
            errorText: number.error ?? error,
            errorMaxLines: 3,
          ),
          onChanged: (_) => _typed(number, next),
          onSubmitted: (_) => next?.focus.requestFocus(),
        ),
      );

  Widget _band(String key, String what, String band, Color colour) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text.rich(
          key: Key(key),
          TextSpan(
            text: '$what: ',
            style: TextStyle(color: context.colors.textSecondary),
            children: [
              TextSpan(
                text: band,
                style: TextStyle(color: colour, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(heartProvider).byId(_id);
    final colors = context.colors;
    final at = _at;
    final pressure =
        _pressureFine ? PressureBand.of(_upper.value!, _lower.value!) : null;
    final pulse = _pulse.isFine ? PulseBand.of(_pulse.value!) : null;
    return DiscardScope(
      changed: saved != _original,
      isNew: _original == null,
      what: 'measurement',
      handleBack: _handleBack,
      onDiscard: () => switch (_original) {
        final o? => _notifier.save(o),
        null => _notifier.delete(_id),
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_original == null ? 'New measurement' : 'Measurement'),
        ),
        body: PullDownList.children(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _field(
                    _upper,
                    key: 'heartUpper',
                    label: 'Upper',
                    error: _missing(_upper),
                    next: _lower,
                    autofocus: _original == null,
                  ),
                  const SizedBox(width: 10),
                  _field(
                    _lower,
                    key: 'heartLower',
                    label: 'Lower',
                    error: _missing(_lower) ??
                        (_swapped && (!_lower.focus.hasFocus || _lower.isFull)
                            ? 'Must be under the upper'
                            : null),
                    next: _pulse,
                  ),
                  const SizedBox(width: 22),
                  _field(_pulse, key: 'heartPulse', label: 'Pulse'),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (pressure == null && pulse == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Blood pressure (mmHg), pulse (bpm), or both',
                        style: TextStyle(color: colors.textMuted),
                      ),
                    ),
                  if (pressure != null)
                    _band('pressureBand', 'Blood pressure', pressure.label,
                        pressure.level.colour),
                  if (pulse != null)
                    _band(
                        'pulseBand', 'Pulse', pulse.label, pulse.level.colour),
                  if (pressure != null &&
                      HeartReading.veryHigh(_upper.value!, _lower.value!))
                    const _VeryHigh(),
                  if (pressure != null || pulse != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.only(top: 12),
                      child: Wrap(
                        alignment: WrapAlignment.spaceEvenly,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 24,
                        runSpacing: 8,
                        children: [
                          if (pressure != null)
                            CuffGauge(
                              upper: _upper.value!,
                              lower: _lower.value!,
                              pulse: _pulse.isFine ? _pulse.value : null,
                              colour: pressure.level.colour,
                              // Entered, not opened as it was.
                              play: _upper.value != _original?.upper ||
                                  _lower.value != _original?.lower,
                            ),
                          if (pulse != null)
                            BeatingHeart(
                              pulse: _pulse.value!,
                              colour: pulse.level.colour,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              key: const Key('heartPalpitations'),
              title: const Text('Palpitations'),
              subtitle: const Text('Felt your heart pound, race or skip'),
              value: _palpitations,
              onChanged: (on) {
                _palpitations = on ?? false;
                _change();
              },
            ),
            ListTile(
              key: const Key('heartDay'),
              leading: const Icon(Icons.calendar_today),
              title: const Text('Day'),
              trailing: Text(formatDay(at, today: _now)),
              onTap: _pickDay,
            ),
            ListTile(
              key: const Key('heartTime'),
              leading: const Icon(Icons.schedule),
              title: const Text('Time'),
              trailing: Text(readingTime(at)),
              onTap: _pickTime,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilterChip(
                  key: const Key('heartRound'),
                  label: const Text('Round to half hour'),
                  selected: _rounded,
                  // Nothing to round on the half hour already.
                  onSelected: _rounded || _exact.minute % 30 != 0
                      ? (on) {
                          _rounded = on;
                          _change();
                        }
                      : null,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              child: TextField(
                key: const Key('heartNote'),
                selectionControls: lowHandles,
                controller: _note,
                minLines: 1,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'After coffee, slept badly…',
                ),
                onChanged: (_) => _change(),
              ),
            ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                child: DangerButton(
                  key: const Key('deleteReading'),
                  label: 'Delete measurement',
                  onPressed: () => _delete(saved),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Said with a blood pressure over 180 or over 120.
class _VeryHigh extends StatelessWidget {
  const _VeryHigh();

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('veryHigh'),
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: HeartColours.high),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          'Very high. Rest a few minutes and measure again. If it stays '
          'this high, call a doctor; with chest pain, shortness of breath, '
          'weakness, numbness, or trouble seeing or speaking, call '
          'emergency services.',
          style: TextStyle(color: context.colors.textPrimary, height: 1.35),
        ),
      );
}
