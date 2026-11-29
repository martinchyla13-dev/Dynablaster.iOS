#pragma once

void closeAudio();
void setAudioVolume(float gain);
bool audioActive();
bool audioHasSignal();
void pumpAudio();
void drainDosAudio();
void audioDiagnostics(unsigned &count, unsigned &drops, unsigned &underflows);
#ifndef NDEBUG
void suppressAudioOutputForTest(bool suppress);
#endif
