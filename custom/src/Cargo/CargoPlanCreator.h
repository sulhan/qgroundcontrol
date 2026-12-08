#pragma once

#include "PlanCreator.h"

/// "New Plan" entry: takeoff -> cargo delivery -> return to launch.
class CargoPlanCreator : public PlanCreator
{
    Q_OBJECT

public:
    explicit CargoPlanCreator(PlanMasterController *planMasterController);

    Q_INVOKABLE void createPlan(const QGeoCoordinate &mapCenterCoord) final;
};
