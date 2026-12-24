#pragma once

#include "PlanCreator.h"

/// "New Plan" entry for spraying tree by tree: takeoff (to the drone height) -> trees -> return to launch.
class TreePlanCreator : public PlanCreator
{
    Q_OBJECT

public:
    explicit TreePlanCreator(PlanMasterController *planMasterController);

    Q_INVOKABLE void createPlan(const QGeoCoordinate &mapCenterCoord) final;
};
