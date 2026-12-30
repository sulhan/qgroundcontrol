#pragma once

#include "PlanCreator.h"

/// "New Plan" entry: takeoff -> spray pattern -> return to launch.
class SprayPlanCreator : public PlanCreator
{
    Q_OBJECT

public:
    explicit SprayPlanCreator(PlanMasterController *planMasterController);

    Q_INVOKABLE void createPlan(const QGeoCoordinate &mapCenterCoord) final;
};
