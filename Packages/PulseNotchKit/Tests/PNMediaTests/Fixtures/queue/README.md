# Up Next fixtures

Constructed by hand, **not recorded from live services**:

- `spotify-*.json`: from the Spotify Web API reference (`GET /v1/me/player/queue` →
  `{currently_playing, queue: [TrackObject|EpisodeObject]}`; token endpoint
  `POST https://accounts.spotify.com/api/token`). Ids and names are invented.
- `pear-*.json`: ⚠︎ guessed shapes for Pear Desktop's API Server `GET /api/v1/queue` (YouTube
  `playlistPanelVideoRenderer` items, and a flat variant). The real schema is unverified.
- Apple Music AppleScript output is built inline in QueueTests.swift (it uses ASCII 30/31 separators).
