#ifndef DYNA_IOS_H
#define DYNA_IOS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

int dyna_ios_game_key(int scancode, int pressed);
void dyna_ios_legacy_key(int scancode, int pressed);
void dyna_ios_release_game_keys(void);
void dyna_ios_session_start(void);
void dyna_ios_ui_heartbeat(void);
void dyna_ios_log_health(void);
unsigned dyna_ios_timer_count(void);
void dyna_ios_pause_state(int requested, int waiting);
void dyna_ios_audio_route(int available);
void dyna_ios_audio_paused(int paused);
void dyna_ios_audio_callback(unsigned underrun);
void dyna_ios_audio_metrics(unsigned droppedBlocks, unsigned recoveries);

#ifdef __cplusplus
}
#endif
#endif
