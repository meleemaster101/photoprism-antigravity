package query

import (
	"strings"

	"github.com/photoprism/photoprism/internal/entity"
)

// ThumbSource is an entity whose indexed thumb column holds a thumbnail file hash or a crop name.
type ThumbSource interface {
	TableName() string
}

// ThumbSources lists the entities with a thumb column: cache cleanup keeps the thumbnails of the hashes they hold,
// and the thumbnail API renders only the crops they name, so a new source is added here for both.
var ThumbSources = []ThumbSource{
	entity.Marker{},
	entity.Subject{},
	entity.Album{},
	entity.Label{},
	entity.User{},
}

// CropThumbExists reports whether any thumb source holds the exact crop name, including soft-deleted rows.
func CropThumbExists(name string) bool {
	if name == "" || len(ThumbSources) == 0 {
		return false
	}

	parts := make([]string, len(ThumbSources))
	args := make([]any, len(ThumbSources))

	for i, src := range ThumbSources {
		parts[i] = "SELECT thumb FROM " + src.TableName() + " WHERE thumb = ?"
		args[i] = name
	}

	var found []string

	if err := UnscopedDb().Raw(strings.Join(parts, " UNION ALL ")+" LIMIT 1", args...).Scan(&found).Error; err != nil {
		log.Errorf("crop: %s (find name)", err)
		return false
	}

	return len(found) > 0
}
