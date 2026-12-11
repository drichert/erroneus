// Shared mixer widgets. A linear dB scale makes faders and meters easy to read.
(
~erroneusLevelPosition = { |amp|
    amp.max(0.001).ampdb.linlin(-60, 0, 0, 1)
};
~erroneusLevelAmp = { |position|
    if(position <= 0, { 0 }, { position.linlin(0, 1, -60, 0).dbamp })
};
~erroneusLevelLabel = { |amp|
    if(amp <= 0, { "-inf dB" }, { amp.ampdb.round(0.1).asString ++ " dB" })
};

// Returns the standard panel row shape, so reset, mute and refresh still
// address the same amp control. The fader's position is logarithmic in gain.
~erroneusLevelFader = { |window, x, y, height, action|
    var slider, readout;
    StaticText(window, Rect(x, y - 20, 60, 18)).string_("Level");
    slider = Slider(window, Rect(x + 16, y, 26, height));
    readout = StaticText(window, Rect(x, y + height + 3, 74, 20));
    slider.action_({ |widget|
        var amp = ~erroneusLevelAmp.value(widget.value);
        action.value(amp);
        readout.string_(~erroneusLevelLabel.value(amp));
    });
    [\amp, slider, readout, nil]
};

// The left/right bars show post-fader audio peaks, with a shared dBFS scale.
~erroneusStereoMeter = { |window, x, y, height, heading|
    var bars, readouts;
    StaticText(window, Rect(x, y - 24, 94, 18)).string_(heading);
    bars = 2.collect({ |channel|
        LevelIndicator(window, Rect(x + (channel * 19), y, 16, height))
            .style_(\continuous)
            .warning_(~erroneusLevelPosition.value((-6).dbamp))
            .critical_(~erroneusLevelPosition.value((-3).dbamp))
            .value_(0)
    });
    [0, -6, -12, -24, -36, -48, -60].do({ |db|
        var labelY = y + ((0 - db) / 60 * (height - 1)) - 8;
        StaticText(window, Rect(x + 40, labelY, 40, 16))
            .font_(Font.default.copy.size_(10))
            .string_(db.asString);
    });
    readouts = 2.collect({ |channel|
        StaticText(window, Rect(x + (channel * 47), y + height + 3, 46, 18))
            .font_(Font.default.copy.size_(10))
            .string_(["L -inf", "R -inf"][channel])
    });
    (bars: bars, readouts: readouts)
};

~erroneusUpdateStereoMeter = { |meter, peaks|
    2.do({ |channel|
        var amp = peaks[channel], label;
        label = if(amp <= 0, { "-inf" }, { amp.ampdb.round(1).asInteger.asString });
        meter[\bars][channel].value_(~erroneusLevelPosition.value(amp));
        meter[\readouts][channel].string_(["L ", "R "][channel] ++ label);
    });
};
)
