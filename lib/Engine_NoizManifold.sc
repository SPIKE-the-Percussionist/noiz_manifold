// Engine_NoizManifold
// noiz manifold v0.9 - SPIKE the Percussionist
// three closed strings, each 8 tuned resonators (Ringz),
// excited by live input, a sample, dust noise and plucks.
// each string's "world" (manifold) sets its ratios, levels, warp and ring
// (v0.4: per string; the all-strings commands are kept).
// strings -> private mix bus -> master (level rider, drive, limiter)
// v0.5: master blends in the dry live input (bal: 0 = strings only)
// v0.6: dust depth + clocked dust hits; one effect per string
//       (delay / fold / autopan, crossfaded); "the bulk" reverb on the master
// v0.8.1: the level riders follow at audio rate with a long release and a
//         smoothed gain. The old control-rate riders (fast release) wobbled
//         the gain inside each cycle of a hot mode: a gritty, bit-crushed fuzz.
// v0.9: bMod / dMod, fast LFO inputs for brightness and ring (the world's
//       own brightness and ring keep gliding at the glide time)

Engine_NoizManifold : CroneEngine {
	var strings, master, mixBus, sampBuf, emptyBuf, ampBuses, ratios, amps;
	var sampSynth, sampBus;

	*new { arg context, doneCallback;
		^super.new(context, doneCallback);
	}

	alloc {
		var s = context.server;
		ratios = Array.fill(3, { Array.series(8, 1, 1) });
		amps = Array.fill(3, { Array.fill(8, { |i| 1 / (i + 1) }) });
		emptyBuf = Buffer.alloc(s, 64, 1);
		ampBuses = Array.fill(3, { Bus.control(s, 1) });
		mixBus = Bus.audio(s, 2);
		sampBus = Bus.audio(s, 1);  // v0.9.5: one sample player, heard by strings and output

		SynthDef(\noizManifoldString, {
			arg in = 0, out = 0, ampOut = 0, sampIn = 0,
			freq = 110, lvl = 1, inAmp = 0.5, sampAmp = 0,
			internal = 0.3, dens = 3, warp = 0.2, warpRate = 0.2,
			decay = 3, freeze = 0, bright = 0.6, spread = 0.5, glide = 1.5,
			dustDepth = 1, fx = 0, fxAmt = 0, dtime = 0.5, fb = 0.4,
			foldDrive = 0.5, panRate = 0.25, bMod = 0, dMod = 1;

			var rat = Lag.kr(\ratios.kr(Array.series(8, 1, 1)), glide);
			var amz = Lag.kr(\amps.kr(Array.fill(8, { |i| 1 / (i + 1) })), glide);
			var trig = \t_pluck.tr(0);
			var f = Lag.kr(freq, 0.05);
			var br = (Lag.kr(bright, glide) + Lag.kr(bMod, 0.05)).clip(0, 1);
			var dtrig = \t_dhit.tr(0);
			var dec, live, samp, dimp, dust, pluck, exc, modes, sig;
			var fxi, fxa, fbk, dl, dOut, fw, fOut, pOut;

			dec = Lag.kr(decay, glide) * Lag.kr(dMod, 0.05) * (1 + (Lag.kr(freeze, 0.5) * 30));
			live = Mix(In.ar(in, 2)) * inAmp;
			samp = In.ar(sampIn, 1) * sampAmp;
			// dust: random hits (depth 0 = all the same size, 1 = random sizes)
			// plus clocked hits sent from lua
			dimp = Dust.ar(dens);
			dimp = ((dimp > 0) * (1 - dustDepth)) + (dimp * dustDepth);
			dimp = dimp + (T2A.ar(dtrig) * \dhitAmp.kr(1));
			dust = Decay2.ar(dimp, 0.001, 0.03) * PinkNoise.ar * internal;
			pluck = Decay2.ar(T2A.ar(trig), 0.001, 0.05) * WhiteNoise.ar;
			// v0.1 sound: everything excites the resonators directly
			exc = live + samp + dust + pluck;
			exc = LPF.ar(exc, br.linexp(0, 1, 400, 12000));

			modes = Array.fill(8, { |k|
				var wob = LFNoise2.kr(warpRate * ((k * 0.37) + 1)) * warp * 0.06 * (k + 1).sqrt;
				var mf = (f * rat[k] * (1 + wob)).clip(20, 16000);
				var r = Ringz.ar(exc, mf, dec / (1 + (k * 0.25 * (1 - br)))) * 0.03;
				var pos = (((k / 7) * 2) - 1) * spread * LFNoise1.kr((warpRate * 0.5) + 0.05).range(0.5, 1);
				// a mode hit dead-on is eased down, not clipped (silent below 0.5)
				r = r * Lag.ar(0.5 / Amplitude.ar(r, 0.005, 2).max(0.5), 0.03);
				Pan2.ar(r * amz[k], pos)
			});

			sig = Mix(modes) * Lag.kr(lvl, 0.1);
			Out.kr(ampOut, Amplitude.kr(Mix(sig), 0.01, 0.2));

			// v0.6: this string's effect (0 delay, 1 fold, 2 autopan)
			fxi = Lag.kr(fx, 0.05);
			fxa = Lag.kr(fxAmt, 0.1);
			// delay: ping-pong, feedback softly saturated
			fbk = LocalIn.ar(2);
			dl = DelayC.ar(sig + fbk, 2, Lag.kr(dtime, 0.3).clip(0.01, 1.99));
			LocalOut.ar((LeakDC.ar(dl.reverse) * fb.clip(0, 0.92)).tanh);
			dOut = sig + (dl * fxa);
			// wavefolder
			fw = (sig * (1 + (Lag.kr(foldDrive, 0.1) * 15))).fold2(0.4);
			fOut = XFade2.ar(sig, fw, (fxa * 2) - 1);
			// autopan
			pOut = Balance2.ar(sig[0], sig[1], SinOsc.kr(panRate) * fxa);
			sig = [0, 1].collect({ |ch| SelectX.ar(fxi, [dOut[ch], fOut[ch], pOut[ch]]) });
			Out.ar(out, sig);
		}).add;

		SynthDef(\noizManifoldSamp, {
			arg out = 0, buf = 0, sampRate = 1;
			Out.ar(out, PlayBuf.ar(1, buf, BufRateScale.kr(buf) * sampRate, loop: 1));
		}).add;

		SynthDef(\noizManifoldMaster, {
			arg in = 0, out = 0, live = 0, sampIn = 0, drive = 0.1, amp = 0.6, bal = 0, sampBal = 0,
			bulk = 0, bulkDamp = 0.5;
			var sig = In.ar(in, 2);
			var dry = In.ar(live, 2);
			var b = Lag.kr(bal, 0.1) * 0.5pi;
			var sb = Lag.kr(sampBal, 0.1) * 0.5pi;
			var dsamp = In.ar(sampIn, 1) ! 2;
			var bk = Lag.kr(bulk, 0.2);
			sig = sig * Lag.ar(0.8 / Amplitude.ar(Mix(sig), 0.005, 2).max(0.8), 0.03);
			sig = (sig * (1 + (drive * 8))).tanh / (1 + (drive * 2));
			sig = LeakDC.ar(sig);
			// v0.6: "the bulk", one shared reverb for the strings
			sig = FreeVerb2.ar(sig[0], sig[1], bk * 0.6, 0.3 + (bk * 0.65), Lag.kr(bulkDamp, 0.2));
			// equal-power live/strings balance
			// v0.9.5: and sample / strings, each trading the strings for its own source
			sig = (sig * b.cos * sb.cos) + (dry * b.sin) + (dsamp * sb.sin);
			sig = Limiter.ar(sig * amp, 0.95);
			Out.ar(out, sig);
		}).add;

		s.sync;

		strings = Array.fill(3, { |i|
			Synth.new(\noizManifoldString, [
				\in, context.in_b[0].index,
				\out, mixBus.index,
				\ampOut, ampBuses[i].index,
				\sampIn, sampBus.index,
				\freq, 110 * [1, 1.5, 2][i]
			], context.xg, \addToHead)
		});
		master = Synth.new(\noizManifoldMaster, [
			\in, mixBus.index,
			\live, context.in_b[0].index,
			\sampIn, sampBus.index,
			\out, context.out_b.index
		], context.xg, \addToTail);

		sampSynth = Synth.new(\noizManifoldSamp, [\out, sampBus.index, \buf, emptyBuf.bufnum],
			context.xg, \addToHead);  // head: before the strings

		// one resonator mode: string, mode, ratio, level
		this.addCommand(\mode, "iiff", { |msg|
			var n = msg[1].asInteger.clip(0, 2);
			var i = msg[2].asInteger.clip(0, 7);
			ratios[n][i] = msg[3];
			amps[n][i] = msg[4];
			strings[n].setn(\ratios, ratios[n], \amps, amps[n]);
		});

		// per string
		this.addCommand(\freq, "if", { |msg| strings[msg[1].asInteger.clip(0, 2)].set(\freq, msg[2]) });
		this.addCommand(\lvl, "if", { |msg| strings[msg[1].asInteger.clip(0, 2)].set(\lvl, msg[2]) });
		this.addCommand(\pluck, "i", { |msg| strings[msg[1].asInteger.clip(0, 2)].set(\t_pluck, 1) });

		// per string world character (v0.4): string, value
		[[\sDens, \dens], [\sWarp, \warp], [\sWarpRate, \warpRate],
		 [\sDecay, \decay], [\sBright, \bright], [\sSpread, \spread],
		 [\sFx, \fx], [\sFxAmt, \fxAmt], [\sBMod, \bMod], [\sDMod, \dMod]].do({ |pair|
			this.addCommand(pair[0], "if", { |msg|
				strings[msg[1].asInteger.clip(0, 2)].set(pair[1], msg[2])
			});
		});

		// clocked dust hit: string, size
		this.addCommand(\dustHit, "if", { |msg|
			strings[msg[1].asInteger.clip(0, 2)].set(\dhitAmp, msg[2], \t_dhit, 1)
		});

		// all strings
		[\inAmp, \sampAmp, \internal, \dens, \warp, \warpRate,
		 \decay, \freeze, \bright, \spread, \glide,
		 \dustDepth, \dtime, \fb, \foldDrive, \panRate].do({ |key|
			this.addCommand(key, "f", { |msg| strings.do({ |x| x.set(key, msg[1]) }) });
		});

		// master
		[\drive, \amp, \bal, \sampBal, \bulk, \bulkDamp].do({ |key|
			this.addCommand(key, "f", { |msg| master.set(key, msg[1]) });
		});

		// v0.9.4: was \load, which clashed with norns's own engine.load
		this.addCommand(\loadSample, "s", { |msg|
			var path = msg[1].asString;
			Buffer.readChannel(context.server, path, channels: [0], action: { |b|
				var old = sampBuf;
				sampBuf = b;
				sampSynth.set(\buf, b.bufnum);
				if(old.notNil, { old.free });
			});
		});

		this.addCommand(\sampRate, "f", { |msg| sampSynth.set(\sampRate, msg[1]) });

		3.do({ |i|
			this.addPoll(("amp" ++ (i + 1)).asSymbol, { ampBuses[i].getSynchronous });
		});
	}

	free {
		strings.do({ |x| x.free });
		master.free;
		sampSynth.free;
		if(sampBuf.notNil, { sampBuf.free });
		emptyBuf.free;
		ampBuses.do({ |b| b.free });
		mixBus.free;
		sampBus.free;
	}
}
