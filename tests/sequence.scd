// Headless checks of the step sequence model (erroneus-sequence.scd).
(
var fail = { |msg| Error(msg).throw };
var spans = { |ids| ids.collect({ |i| [i * 1000, (i + 1) * 1000] }) };
var order = { |seq| seq[\steps].collect({ |s| if(s[\kind] == \rest, { \r }, { s[\span][0] div: 1000 }) }) };
var seq, id, c1, c2, a, b;
try({
    thisProcess.interpreter.executeFile("erroneus-sequence.scd");
    seq = ~erroneusSeqNew.value;

    // Selection builds the sequence in file order, as one undo step.
    ~erroneusSeqSync.value(seq, spans.value([3, 1, 2]));
    if(order.value(seq) != [1, 2, 3], { fail.value("initial order: " ++ order.value(seq)) });
    if(seq[\undo].size != 1, { fail.value("sync must be one undo step") });
    ~erroneusSeqSync.value(seq, spans.value([1, 2, 3]));
    if(seq[\undo].size != 1, { fail.value("no-op sync must not record history") });

    // New region slots in beside its neighbours; manual order is preserved.
    ~erroneusSeqMove.value(seq, seq[\steps][0][\id], 2);
    if(order.value(seq) != [2, 3, 1], { fail.value("move: " ++ order.value(seq)) });
    ~erroneusSeqSync.value(seq, spans.value([1, 2, 3, 5]));
    if(order.value(seq) != [2, 3, 5, 1], { fail.value("insert after nearest earlier: " ++ order.value(seq)) });
    ~erroneusSeqSync.value(seq, spans.value([0, 1, 2, 3, 5]));
    if(order.value(seq) != [2, 3, 5, 0, 1], { fail.value("insert before nearest later: " ++ order.value(seq)) });

    // Deselecting removes steps (all duplicates), rests survive.
    ~erroneusSeqInsertRest.value(seq, 1);
    ~erroneusSeqDuplicate.value(seq, seq[\steps][0][\id]);
    if(order.value(seq) != [2, 2, \r, 3, 5, 0, 1], { fail.value("rest+dup: " ++ order.value(seq)) });
    if(seq[\steps][0][\id] == seq[\steps][1][\id], { fail.value("duplicate needs a new id") });
    ~erroneusSeqSync.value(seq, spans.value([0, 1, 3, 5]));
    if(order.value(seq) != [\r, 3, 5, 0, 1], { fail.value("deselect: " ++ order.value(seq)) });

    // Delete is undoable; deleting a selected region suppresses it from sync.
    id = seq[\steps][1][\id];
    ~erroneusSeqDelete.value(seq, id);
    ~erroneusSeqSync.value(seq, spans.value([0, 1, 3, 5]));
    if(order.value(seq) != [\r, 5, 0, 1], { fail.value("suppressed delete came back: " ++ order.value(seq)) });
    ~erroneusSeqUndo.value(seq);  // the repeat sync was a no-op, so this undoes the delete
    if(order.value(seq) != [\r, 3, 5, 0, 1], { fail.value("undo delete: " ++ order.value(seq)) });
    ~erroneusSeqRedo.value(seq);
    if(order.value(seq) != [\r, 5, 0, 1], { fail.value("redo delete: " ++ order.value(seq)) });
    ~erroneusSeqRestoreSuppressed.value(seq);
    if(order.value(seq) != [\r, 5, 0, 1, 3], { fail.value("restore suppressed: " ++ order.value(seq)) });

    // Undo history is cut by a new edit after undo.
    ~erroneusSeqUndo.value(seq);
    ~erroneusSeqInsertRest.value(seq);
    if(seq[\redo].size != 0, { fail.value("redo stack must clear on new edit") });

    // Length: auto follows steps, fixed pads with rests.
    c1 = ~erroneusSeqCompile.value(seq);
    if(c1.size != seq[\steps].size, { fail.value("auto length") });
    ~erroneusSeqSetAutoLength.value(seq, false);
    ~erroneusSeqSetLength.value(seq, 8);
    ~erroneusSeqSetStepDiv.value(seq, 2);
    c2 = ~erroneusSeqCompile.value(seq);
    if(c2.size != 8, { fail.value("fixed length") });
    if(c2[3][\beat] != 1.5, { fail.value("step length in beats") });
    if(c2.last[\kind] != \rest, { fail.value("padding must be rests") });

    // Tail and rolls.
    id = seq[\steps].detect({ |s| s[\kind] == \region })[\id];
    ~erroneusSeqSetTail.value(seq, id, 2);
    ~erroneusSeqSetRepeat.value(seq, id, (rate: 8, ramp: 1, decay: 0.9, seed: 7, jitter: 0.5));
    a = ~erroneusSeqCompile.value(seq).detect({ |s| s[\id] == id });
    b = ~erroneusSeqCompile.value(seq).detect({ |s| s[\id] == id });
    if(a[\tailBeats] != 1.0, { fail.value("tail beats") });
    if(a[\hits].size != 8, { fail.value("roll hit count") });
    if(a[\hits] != b[\hits], { fail.value("roll must be deterministic for a seed") });
    if(a[\hits][7][\beat] - a[\hits][6][\beat] >= (a[\hits][1][\beat] - a[\hits][0][\beat]), { fail.value("positive ramp must accelerate") });
    if(a[\hits][7][\amp] >= a[\hits][0][\amp], { fail.value("decay") });
    if(a[\hits].last[\beat] >= (a[\beat] + 0.5), { fail.value("roll escaped its step") });

    "ERRONEUS_SEQUENCE_TEST_OK".postln;
}, { |e| e.errorString.postln; e.dumpBackTrace; "ERROR: sequence test failed".postln; });
0.exit;
)
