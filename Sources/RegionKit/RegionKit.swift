/// Region mechanism ("cloaked reach", exposé Appendix G).
///
/// Phase 3 adds projection, km grid, planar-Laplace noise, per-user grid
/// shift, sticky release cache and the cell-set query.
public enum RegionKit {
    /// Smallest allowed cell edge in kilometres (c_min).
    public static let minimumCellEdgeKm = 5.0
}
