class PlanError(Exception):
    def __init__(self, kind, detail):
        super().__init__("%s: %r" % (kind, detail))
        self.kind = kind
        self.detail = detail
