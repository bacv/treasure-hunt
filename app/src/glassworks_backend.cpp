#include "glassworks_backend.h"

#include "logos_sdk.h"

QString GlassworksBackend::play()
{
    return modules().treasure_hunt.launch();
}

QString GlassworksBackend::refresh()
{
    return modules().treasure_hunt.status();
}
