// Included by the iOS DOSBox frontend, whose SDL surface is owned by the DOS thread.
#include "../ios/dyna_bomb_model.h"
#include <memory>

namespace {
struct BombAppearance {
	std::vector<uint32_t> photo;
	std::vector<dyna::BombTile> samples;
	int size;
};
std::shared_ptr<const BombAppearance> bombAppearance;
std::mutex frameMutex;
std::vector<uint32_t> rawFrame;
int rawW, rawH;
std::vector<uint32_t> composition;
std::atomic<bool> compositorRefresh{false};
std::atomic<unsigned> paintedFrames{0};

bool copySurface(SDL_Surface *surface, std::vector<uint32_t> &dest)
{
	if (!surface || !surface->pixels || surface->w < 1 || surface->h < 1 ||
	    surface->w > 1280 || surface->h > 1024) return false;
	dest.resize(size_t(surface->w) * surface->h);
	const auto *format = surface->format;
	if (!format->palette) {
		const Uint32 code = SDL_MasksToPixelFormatEnum(format->BitsPerPixel, format->Rmask,
			format->Gmask, format->Bmask, format->Amask);
		if (code != SDL_PIXELFORMAT_UNKNOWN &&
		    SDL_ConvertPixels(surface->w, surface->h, code, surface->pixels, surface->pitch,
		                      SDL_PIXELFORMAT_ABGR8888, dest.data(), surface->w*4) == 0)
			return true;
	}
	SDL_Surface *rgba = SDL_CreateRGBSurfaceFrom(dest.data(), surface->w, surface->h, 32,
		surface->w * 4, 0xff, 0xff00, 0xff0000, 0);
	if (!rgba) return false;
	int result = SDL_BlitSurface(surface, nullptr, rgba, nullptr);
	SDL_FreeSurface(rgba);
	return result == 0;
}
}

extern "C" int dyna_bomb_validate(DynaBombSample sample, DynaBombRect *rect)
{
	return rect && sample.bomb && sample.empty && dyna::validDimensions(sample.w, sample.h) &&
	       dyna::silhouette(sample.bomb, sample.empty, sample.w, sample.h, sample.w, sample.w, *rect);
}

extern "C" int dyna_bomb_estimate(const uint32_t *pixels, int w, int h, int horizontal)
{
	return pixels ? dyna::estimate(pixels, w, h, horizontal != 0) : 0;
}

extern "C" int dyna_bomb_snap(int x, int y, int w, int h, int tw, int th, int px, int py, DynaBombRect *out)
{
	return out && dyna::snap(x, y, w, h, tw, th, px, py, *out);
}

extern "C" int dyna_bomb_fit(const uint32_t *pixels, int w, int h, int tw, int th,
                            int bx, int by, int ex, int ey, DynaBombRect *bomb, DynaBombRect *empty)
{
	return bomb && empty && dyna::fit(pixels, w, h, tw, th, bx, by, ex, ey, *bomb, *empty);
}

extern "C" void dyna_bomb_configure(const uint32_t *photo, int size, const DynaBombSample *samples, size_t count)
{
	std::shared_ptr<const BombAppearance> next;
	if (photo && size > 0 && size <= 256 && samples && count) {
		auto configured = std::make_shared<BombAppearance>();
		configured->size = size;
		configured->photo.assign(photo, photo + size*size);
		for (size_t i = 0; i < std::min(count, size_t(8)); ++i) {
			const auto &sample = samples[i];
			DynaBombRect box;
			if (!dyna_bomb_validate(sample, &box) || sample.frameW < sample.w || sample.frameH < sample.h)
				continue;
			auto n = sample.w * sample.h;
			configured->samples.push_back({sample.w, sample.h, sample.frameW, sample.frameH,
				dyna::modulo(sample.x, sample.w), dyna::modulo(sample.y, sample.h), box,
				{sample.bomb, sample.bomb+n}, {sample.empty, sample.empty+n}});
		}
		if (!configured->samples.empty()) next = std::move(configured);
	}
	std::atomic_store(&bombAppearance, std::move(next));
	compositorRefresh.store(true, std::memory_order_release);
}

extern "C" void dyna_bomb_capture()
{
	const std::lock_guard<std::mutex> lock(frameMutex);
	if (sdl.desktop.type == SCREEN_SURFACE && copySurface(sdl.surface, rawFrame)) {
		rawW = sdl.surface->w;
		rawH = sdl.surface->h;
	} else {
		rawW = rawH = 0;
		rawFrame.clear();
	}
}

extern "C" size_t dyna_bomb_copy_frame(uint32_t *buffer, size_t capacity, int *w, int *h)
{
	const std::lock_guard<std::mutex> lock(frameMutex);
	*w = rawW;
	*h = rawH;
	if (buffer && capacity >= rawFrame.size()) std::copy(rawFrame.begin(), rawFrame.end(), buffer);
	return rawFrame.size();
}

extern "C" const uint32_t *dyna_bomb_composite(SDL_Surface *surface)
{
	auto appearance = std::atomic_load(&bombAppearance);
	if (!appearance || std::none_of(appearance->samples.begin(), appearance->samples.end(),
		[surface](const dyna::BombTile &tile) { return tile.frameW == surface->w && tile.frameH == surface->h; }))
		return nullptr;
	if (!copySurface(surface, composition)) return nullptr;
	bool changed = false;
	for (const auto &sample : appearance->samples)
		changed |= dyna::composite(composition.data(), surface->w, surface->h, sample,
		                            appearance->photo.data(), appearance->size);
	return changed ? composition.data() : nullptr;
}

extern "C" void dyna_bomb_presented() { ++paintedFrames; }
extern "C" unsigned dyna_bomb_present_count() { return paintedFrames.load(); }
extern "C" void dyna_bomb_clear_frame()
{
	const std::lock_guard<std::mutex> lock(frameMutex);
	rawFrame.clear();
	rawW = rawH = 0;
	paintedFrames = 0;
}
