#pragma once

#include "logos_module_context.h"
#include "rep_glassworks_source.h"

class GlassworksBackend : public GlassworksSimpleSource, public LogosModuleContext
{
public:
    QString play() override;
    QString refresh() override;
};
