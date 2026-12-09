import "package:flutter/material.dart";

/// Shared [RouteObserver] for resuming camera previews after modal routes pop.
final RouteObserver<ModalRoute<void>> inventreeRouteObserver =
    RouteObserver<ModalRoute<void>>();
